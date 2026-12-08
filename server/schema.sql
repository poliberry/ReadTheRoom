-- Read The Room database schema (Neon Postgres 18).
-- Idempotent: safe to run repeatedly. The game server also runs it on cold start.
-- NOTE: tables subscribed to with Neon Realtime (room_views, room_hands, room_members)
-- must have a primary key and must NOT have row level security enabled.

CREATE TABLE IF NOT EXISTS profiles (
  user_id uuid PRIMARY KEY,
  name text NOT NULL,
  avatar int NOT NULL DEFAULT 0,
  games_played int NOT NULL DEFAULT 0,
  games_won int NOT NULL DEFAULT 0,
  rounds_won int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Profile pictures (small square images, ~10-40 KB), served by GET /photos/:userId.
-- profiles.photo_version is bumped on every change so clients can cache images forever.
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS photo_version int NOT NULL DEFAULT 0;
-- Card Points: won at random by winning rounds/games, spent on custom cards.
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS card_points int NOT NULL DEFAULT 0;
CREATE TABLE IF NOT EXISTS profile_photos (
  user_id uuid PRIMARY KEY,
  mime text NOT NULL,
  image bytea NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS packs (
  id text PRIMARY KEY,
  owner_id uuid,
  owner_name text,
  name text NOT NULL,
  description text NOT NULL DEFAULT '',
  is_public boolean NOT NULL DEFAULT false,
  is_official boolean NOT NULL DEFAULT false,
  prompt_count int NOT NULL DEFAULT 0,
  response_count int NOT NULL DEFAULT 0,
  play_count int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS packs_owner_idx ON packs (owner_id);
CREATE INDEX IF NOT EXISTS packs_public_idx ON packs (is_public, play_count DESC);

CREATE TABLE IF NOT EXISTS pack_cards (
  id bigserial PRIMARY KEY,
  pack_id text NOT NULL REFERENCES packs (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('prompt', 'response')),
  text text NOT NULL,
  pick smallint NOT NULL DEFAULT 1,
  position int NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS pack_cards_pack_idx ON pack_cards (pack_id, kind, position);

CREATE TABLE IF NOT EXISTS rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  host_id uuid NOT NULL,
  is_public boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'lobby',
  state jsonb NOT NULL, -- full authoritative engine state (secret: decks + hands)
  version int NOT NULL DEFAULT 1,
  player_count int NOT NULL DEFAULT 0,
  max_players int NOT NULL DEFAULT 8,
  pack_names text[] NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS rooms_public_idx ON rooms (is_public, status, updated_at DESC);

-- Public projection of the room state (what every member may see). Live-queried.
CREATE TABLE IF NOT EXISTS room_views (
  room_id uuid PRIMARY KEY REFERENCES rooms (id) ON DELETE CASCADE,
  version int NOT NULL,
  view jsonb NOT NULL
);

CREATE TABLE IF NOT EXISTS room_members (
  room_id uuid NOT NULL REFERENCES rooms (id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  joined_at timestamptz NOT NULL DEFAULT now(),
  last_seen timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (room_id, user_id)
);
CREATE INDEX IF NOT EXISTS room_members_user_idx ON room_members (user_id);

-- Each player's private hand. Live-queried per user (sealed with their user id).
CREATE TABLE IF NOT EXISTS room_hands (
  room_id uuid NOT NULL REFERENCES rooms (id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  version int NOT NULL,
  cards jsonb NOT NULL DEFAULT '[]',
  submitted jsonb NOT NULL DEFAULT '[]',
  PRIMARY KEY (room_id, user_id)
);

-- Server-only settings (e.g. OPENROUTER_API_KEY for smarter bots), not readable by other roles.
CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC;
CREATE TABLE IF NOT EXISTS private.settings (
  name text PRIMARY KEY,
  value text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON private.settings FROM PUBLIC;
