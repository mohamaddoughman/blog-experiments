/*
  Round 8: counting rows vs reading a counter
  Question: how much does "how many likes does this post have?" cost, and how do you make it constant?

  This round builds its own small tables:
    dbo.Likes         one row per (post, visitor), primary key (Slug, VisitorId), clustered
    dbo.PostCounters  one row per post, with a Likes counter kept up to date by the application

  Ctrl+M for the actual plan, run "Start" once (a few seconds), then one step at a time.
*/

-- Start ---------------------------------------------------------------------
USE IndexLab;
SET NOCOUNT ON;
SET STATISTICS IO OFF;

DROP TABLE IF EXISTS dbo.Likes;
DROP TABLE IF EXISTS dbo.PostCounters;

CREATE TABLE dbo.Likes
(
    Slug      varchar(100)     NOT NULL,
    VisitorId uniqueidentifier NOT NULL,
    CreatedAt datetime2(0)     NOT NULL,
    CONSTRAINT PK_Likes PRIMARY KEY CLUSTERED (Slug, VisitorId)
);

CREATE TABLE dbo.PostCounters
(
    Slug  varchar(100) NOT NULL CONSTRAINT PK_PostCounters PRIMARY KEY CLUSTERED,
    Likes int          NOT NULL
);

-- 200,000 likes on one popular post, 50 on a quiet one, 100 on each of 1,000 other posts.
INSERT INTO dbo.Likes WITH (TABLOCK) (Slug, VisitorId, CreatedAt)
SELECT 'popular-post', NEWID(), SYSUTCDATETIME() FROM GENERATE_SERIES(1, 200000)
UNION ALL
SELECT 'quiet-post', NEWID(), SYSUTCDATETIME() FROM GENERATE_SERIES(1, 50)
UNION ALL
SELECT CONCAT('post-', FORMAT(p.value, '0000')), NEWID(), SYSUTCDATETIME()
FROM GENERATE_SERIES(1, 1000) AS p
CROSS JOIN GENERATE_SERIES(1, 100) AS v;

INSERT INTO dbo.PostCounters (Slug, Likes)
SELECT Slug, COUNT(*) FROM dbo.Likes GROUP BY Slug;

SET STATISTICS IO ON;
GO

-- 8a. Count the likes of the quiet post (50 likes).
-- Predict: operators ____   Reads: ____
SELECT COUNT(*) FROM dbo.Likes WHERE Slug = 'quiet-post';

-- 8b. Count the likes of the popular post (200,000 likes).
-- Predict: same plan? ____   Reads: ____
SELECT COUNT(*) FROM dbo.Likes WHERE Slug = 'popular-post';

-- 8c. Read the counter instead.
-- Predict: Reads: ____   Would it change with 2 million likes? ____
SELECT Likes FROM dbo.PostCounters WHERE Slug = 'popular-post';

-- 8d. Has visitor X liked the popular post? (Seek on BOTH key columns.)
-- Predict: Reads: ____
DECLARE @someVisitor uniqueidentifier = (SELECT TOP (1) VisitorId FROM dbo.Likes WHERE Slug = 'popular-post');
SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.Likes WHERE Slug = 'popular-post' AND VisitorId = @someVisitor)
            THEN 1 ELSE 0 END AS Liked;

-- 8e. The shape of the tree, and how full its leaf pages are.
EXEC dbo.ShowIndexes N'Likes';

/*
  What to notice
  - 8a vs 8b: same plan (Clustered Index Seek + Stream Aggregate), very different reads.
    The upper pages only say where a slug STARTS; counting means reading every leaf entry for that slug.
  - 8c: about the depth of the tree, whatever the number of likes. The cost moved to the writes:
    the application updates the counter in the same transaction as each like.
  - 8d: with both key columns, the seek lands on one exact row.
  - Compare the ESTIMATED rows of 8a and 8b: the same number for 50 and 200,000 likes. SQL Server turned
    the slug into a parameter and reused one plan for both. That's the start of "parameter sniffing",
    a topic of its own.
*/
