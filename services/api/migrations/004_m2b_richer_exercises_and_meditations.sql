-- 004_m2b_richer_exercises_and_meditations.sql: Richer exercise metadata + expanded meditation practices

ALTER TABLE exercises
  ADD COLUMN IF NOT EXISTS description JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS tips JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS muscles JSONB NOT NULL DEFAULT '{"primary":[],"secondary":[]}'::jsonb,
  ADD COLUMN IF NOT EXISTS difficulty TEXT;

ALTER TABLE meditation_sessions
  DROP CONSTRAINT IF EXISTS meditation_sessions_practice_check;

ALTER TABLE meditation_sessions
  ADD CONSTRAINT meditation_sessions_practice_check
  CHECK (practice IN ('breath_observation', 'body_scan', 'breath_counting', 'loving_kindness', 'focus_reset'));
