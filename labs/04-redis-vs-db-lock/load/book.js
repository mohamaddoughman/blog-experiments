// 1,000 customers try to book seat 12A within half a second. Each booking reads the seat, "charges the card"
// (WORK_MS), then writes. Which lock books it exactly once, and what does each one cost?
//
//   k6 run -e VARIANT=db-updlock load/book.js
//
// Options (all optional):
//   VARIANT      no-lock | db-updlock | optimistic | redis-lock | conditional-update
//   WORK_MS      time between reading the seat and writing it, in ms (default 50: a payment call)
//   LOCK_TTL_MS  how long the Redis lock lives if not released (default 10000)
//   POLL_MS      how often a request waiting for the Redis lock asks again (default 10)
//   REQUESTS     number of customers (default 1000)
//   SPREAD_MS    the customers arrive evenly over this many ms (default 500)
//   API          base URL, or several separated by commas to spread requests over several instances
//                (default http://localhost:5400)

import http from 'k6/http';
import { sleep } from 'k6';
import { Counter, Trend } from 'k6/metrics';

const VARIANT = __ENV.VARIANT || 'no-lock';
const WORK_MS = Number(__ENV.WORK_MS ?? 50);
const LOCK_TTL_MS = Number(__ENV.LOCK_TTL_MS ?? 10000);
const POLL_MS = Number(__ENV.POLL_MS ?? 10);
const REQUESTS = Number(__ENV.REQUESTS || 1000);
const SPREAD_MS = Number(__ENV.SPREAD_MS ?? 500);
const APIS = (__ENV.API || 'http://localhost:5400').split(',').map((url) => url.trim());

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

function bookUrl(api, customer) {
  return `${api}/book?variant=${VARIANT}&customer=${customer}&workMs=${WORK_MS}&lockTtlMs=${LOCK_TTL_MS}&pollMs=${POLL_MS}`;
}

function reset() {
  const res = http.post(`${APIS[0]}/reset`);
  if (res.status !== 204) {
    throw new Error(`Reset failed (${res.status}): is the API running? ${res.body}`);
  }
}

export function setup() {
  // Warm-up: run this variant once on every instance (JIT, EF Core model, first SQL and Redis connections),
  // so the burst measures the locks, not a cold start. Then reset to a free seat.
  reset();
  for (const api of APIS) {
    http.post(bookUrl(api, 'warmup'), null, { responseCallback: http.expectedStatuses(201, 409) });
  }
  reset();
  return { startAt: Date.now() + 2000 };
}

export default function (data) {
  // Customer N arrives at startAt + N * (SPREAD_MS / REQUESTS): about 2 per ms with the defaults.
  const arriveAt = data.startAt + ((__VU - 1) * SPREAD_MS) / REQUESTS;
  const wait = arriveAt - Date.now();
  if (wait > 0) sleep(wait / 1000);

  const api = APIS[__VU % APIS.length];
  const res = http.post(bookUrl(api, `customer-${__VU}`), null, {
    responseCallback: http.expectedStatuses(201, 409), // 409 is a normal answer, not a failure
  });

  bookingMs.add(res.timings.duration);
  if (res.status === 201) booked.add(1);
  else if (res.status === 409) rejected.add(1);
  else failed.add(1);
}

export function teardown() {
  const report = http.get(`${APIS[0]}/report`).json();
  console.log(`DATABASE: seat ${report.seat} owner = ${report.seatOwner ?? '(none)'}`);
}

export function handleSummary(data) {
  const count = (name) => (data.metrics[name] ? data.metrics[name].values.count : 0);
  const ms = data.metrics.booking_ms ? data.metrics.booking_ms.values : {};
  const yes = count('booked_201');
  const lines = [
    '',
    `variant: ${VARIANT}   customers: ${REQUESTS} over ${SPREAD_MS} ms   work: ${WORK_MS} ms   instances: ${APIS.length}`,
    '',
    `  201 "you got seat 12A"   ${yes}`,
    `  409 "already taken"      ${count('rejected_409')}`,
    `  other (errors)           ${count('failed_other')}`,
    '',
    `  customers told "yes" for ONE seat: ${yes}  ->  ${yes === 1 ? 'correct' : yes === 0 ? 'nobody got it' : `${yes - 1} double booking(s)`}`,
    '',
    `  latency: median ${fmt(ms.med)}, p95 ${fmt(ms['p(95)'])}, max ${fmt(ms.max)}`,
    '',
  ];
  return { stdout: lines.join('\n') };
}

function fmt(value) {
  return value === undefined ? '-' : `${value.toFixed(0)} ms`;
}
