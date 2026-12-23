-- 001_init.sql: Initial 3Musts schema

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE users (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  email TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin', 'member')),
  timezone TEXT NOT NULL DEFAULT 'UTC',
  last_seq BIGINT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE invites (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  code TEXT UNIQUE NOT NULL,
  email TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin', 'member')),
  created_by UUID REFERENCES users(id) ON DELETE SET NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  accepted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE refresh_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_name TEXT NOT NULL,
  token_hash TEXT NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_refresh_tokens_user_id ON refresh_tokens (user_id);

CREATE TABLE user_settings (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  work_hours JSONB NOT NULL DEFAULT '{"days":[1,2,3,4,5],"start":"09:00","end":"18:00"}'::jsonb,
  nudge_interval INT NOT NULL DEFAULT 90 CHECK (nudge_interval >= 15),
  equipment JSONB NOT NULL DEFAULT '[]'::jsonb,
  breath_holds BOOLEAN NOT NULL DEFAULT true,
  language TEXT NOT NULL DEFAULT 'en' CHECK (language IN ('en', 'de', 'es')),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE goal_schedule (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  must TEXT NOT NULL CHECK (must IN ('stretch', 'meditate', 'move')),
  valid_from DATE NOT NULL,
  target INT NOT NULL CHECK (target > 0),
  UNIQUE (user_id, must, valid_from)
);

CREATE TABLE exercises (
  id TEXT PRIMARY KEY,
  source TEXT NOT NULL CHECK (source IN ('repdb', 'fedb', 'custom')),
  names JSONB NOT NULL,
  instructions JSONB NOT NULL,
  images JSONB NOT NULL DEFAULT '[]'::jsonb,
  is_unilateral BOOLEAN NOT NULL DEFAULT false
);

CREATE TABLE pool_items (
  exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
  block TEXT NOT NULL CHECK (block IN ('legs', 'core', 'upper')),
  load TEXT NOT NULL CHECK (load IN ('H', 'M', 'L')),
  standing BOOLEAN NOT NULL,
  emphasis TEXT CHECK (emphasis IN ('core', 'back')),
  equipment JSONB NOT NULL DEFAULT '[]'::jsonb,
  PRIMARY KEY (exercise_id, block)
);

CREATE TABLE stretch_sets (
  id TEXT PRIMARY KEY,
  data JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE meditations (
  id TEXT PRIMARY KEY,
  data JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE daily_plans (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  local_date DATE NOT NULL,
  stretch_set TEXT NOT NULL CHECK (stretch_set IN ('A', 'B')),
  legs_exercise_id TEXT NOT NULL REFERENCES exercises(id),
  core_exercise_id TEXT NOT NULL REFERENCES exercises(id),
  upper_exercise_id TEXT NOT NULL REFERENCES exercises(id),
  stretch_target_seconds INT NOT NULL CHECK (stretch_target_seconds > 0),
  meditate_target_seconds INT NOT NULL CHECK (meditate_target_seconds > 0),
  move_target_reps INT NOT NULL CHECK (move_target_reps > 0),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, local_date)
);

CREATE TABLE rep_entries (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  local_date DATE NOT NULL,
  timezone TEXT NOT NULL,
  block TEXT NOT NULL CHECK (block IN ('legs', 'core', 'upper')),
  exercise_id TEXT NOT NULL REFERENCES exercises(id),
  reps INT NOT NULL CHECK (reps > 0),
  occurred_at TIMESTAMPTZ NOT NULL,
  device TEXT NOT NULL,
  deleted_at TIMESTAMPTZ,
  seq BIGINT NOT NULL
);

CREATE INDEX idx_rep_entries_user_seq ON rep_entries (user_id, seq);
CREATE INDEX idx_rep_entries_user_date ON rep_entries (user_id, local_date);

CREATE TABLE stretch_sessions (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  local_date DATE NOT NULL,
  timezone TEXT NOT NULL,
  set_name TEXT NOT NULL CHECK (set_name IN ('A', 'B')),
  active_seconds INT NOT NULL CHECK (active_seconds >= 0),
  started_at TIMESTAMPTZ NOT NULL,
  ended_at TIMESTAMPTZ NOT NULL,
  occurred_at TIMESTAMPTZ NOT NULL,
  device TEXT NOT NULL,
  deleted_at TIMESTAMPTZ,
  seq BIGINT NOT NULL
);

CREATE INDEX idx_stretch_sessions_user_seq ON stretch_sessions (user_id, seq);
CREATE INDEX idx_stretch_sessions_user_date ON stretch_sessions (user_id, local_date);

CREATE TABLE meditation_sessions (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  local_date DATE NOT NULL,
  timezone TEXT NOT NULL,
  practice TEXT NOT NULL CHECK (practice IN ('breath_observation', 'body_scan', 'breath_counting')),
  seconds INT NOT NULL CHECK (seconds >= 0),
  started_at TIMESTAMPTZ NOT NULL,
  ended_at TIMESTAMPTZ NOT NULL,
  occurred_at TIMESTAMPTZ NOT NULL,
  device TEXT NOT NULL,
  deleted_at TIMESTAMPTZ,
  seq BIGINT NOT NULL
);

CREATE INDEX idx_meditation_sessions_user_seq ON meditation_sessions (user_id, seq);
CREATE INDEX idx_meditation_sessions_user_date ON meditation_sessions (user_id, local_date);
