// 1,000 customers try to book seat 12A at the same moment (think: ticket sale opens at 10:00).
//
//   k6 run -e VARIANT=naive load/book.js
//
// Options (all optional):
//   VARIANT    naive | transaction | app-lock | unique-index | seat-read-modify-write | seat-conditional-update
//   REQUESTS   number of customers (default 1000)
//   WINDOW_MS  extra delay between the check and the write, in ms (default 0)
//   SPREAD_MS  the customers arrive evenly over this many ms (default 500). 0 = all in the same millisecond:
//              on Windows that overflows the OS's queue of new connections (~200) and most get "connection refused".
//   API        base URL, or several separated by commas to spread requests over several instances
//              (default http://localhost:5300)

import http from 'k6/http';
import { sleep } from 'k6';
import { Counter, Trend } from 'k6/metrics';

const VARIANT = __ENV.VARIANT || 'naive';
const REQUESTS = Number(__ENV.REQUESTS || 1000);
const WINDOW_MS = Number(__ENV.WINDOW_MS || 0);
const SPREAD_MS = Number(__ENV.SPREAD_MS ?? 500);
const APIS = (__ENV.API || 'http://localhost:5300').split(',').map((url) => url.trim());

const booked = new Counter('booked_201');
const rejected = new Counter('rejected_409');
const failed = new Counter('failed_other');
const bookingMs = new Trend('booking_ms', true);

export const options = {
  scenarios: {
    sale_opens: {
      executor: 'per-vu-iterations', // one customer = one virtual user = one request
      vus: REQUESTS,
      iterations: 1,
      maxDuration: '2m',
    },
  },
};

export function setup() {
  // Warm-up: run this variant's code path once on every instance (JIT, EF Core model, first SQL connection),
  // so the burst measures the race, not a cold start. Then reset to a free seat.
  reset();
  for (const api of APIS) {
    http.post(`${api}/book?variant=${VARIANT}&customer=warmup`, null, {
      responseCallback: http.expectedStatuses(201, 409),
    });
  }
  reset();
  // Every customer waits for this moment, then all of them send at once.
  return { startAt: Date.now() + 2000 };
}

export default function (data) {
  // Customer N arrives at startAt + N * (SPREAD_MS / REQUESTS): about 2 per ms with the defaults.
  const arriveAt = data.startAt + ((__VU - 1) * SPREAD_MS) / REQUESTS;
  const wait = arriveAt - Date.now();
  if (wait > 0) sleep(wait / 1000);

  const api = APIS[__VU % APIS.length];
  const res = http.post(`${api}/book?variant=${VARIANT}&customer=customer-${__VU}&windowMs=${WINDOW_MS}`, null, {
    responseCallback: http.expectedStatuses(201, 409), // 409 is a normal answer, not a failure
  });

  bookingMs.add(res.timings.duration);
  if (res.status === 201) booked.add(1);
  else if (res.status === 409) rejected.add(1);
  else failed.add(1);
}

function reset() {
  const res = http.post(`${APIS[0]}/reset?variant=${VARIANT}`);
  if (res.status !== 204) {
    throw new Error(`Reset failed (${res.status}): is the API running? ${res.body}`);
  }
}

export function teardown() {
  const report = http.get(`${APIS[0]}/report`).json();
  console.log(
    `DATABASE: ${report.bookingRows} booking row(s) for seat ${report.seat}; seat owner = ${report.seatOwner ?? '(none)'}`,
  );
}

export function handleSummary(data) {
  const count = (name) => (data.metrics[name] ? data.metrics[name].values.count : 0);
  const ms = data.metrics.booking_ms ? data.metrics.booking_ms.values : {};
  const yes = count('booked_201');
  const lines = [
    '',
    `variant: ${VARIANT}   customers: ${REQUESTS} over ${SPREAD_MS} ms   window: ${WINDOW_MS} ms   instances: ${APIS.length}`,
    '',
    `  201 "you got seat 12A"   ${yes}`,
    `  409 "already taken"      ${count('rejected_409')}`,
    `  other (errors)           ${count('failed_other')}`,
    '',
    `  customers told "yes" for ONE seat: ${yes}  ->  ${yes <= 1 ? 'correct' : `${yes - 1} double booking(s)`}`,
    '',
    `  latency: median ${fmt(ms.med)}, p95 ${fmt(ms['p(95)'])}, max ${fmt(ms.max)}`,
    '',
  ];
  return { stdout: lines.join('\n') };
}

function fmt(value) {
  return value === undefined ? '-' : `${value.toFixed(0)} ms`;
}
