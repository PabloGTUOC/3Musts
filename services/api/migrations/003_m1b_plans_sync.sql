-- 003_m1b_plans_sync.sql: Add swapped flags + targets snapshot on daily_plans, and tombstones for out-of-order deletes

ALTER TABLE daily_plans
  ADD COLUMN swapped JSONB NOT NULL DEFAULT '{"legs":false,"core":false,"upper":false}'::jsonb,
  ADD COLUMN targets JSONB;

UPDATE daily_plans
SET targets = jsonb_build_object(
  'stretch', stretch_target_seconds,
  'meditate', GREATEST(1, meditate_target_seconds / 60),
  'move', move_target_reps
)
WHERE targets IS NULL;

CREATE TABLE tombstones (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  target_type TEXT NOT NULL CHECK (target_type IN ('rep_entry', 'stretch_session', 'meditation_session')),
  target_id UUID NOT NULL,
  occurred_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, target_type, target_id)
);
