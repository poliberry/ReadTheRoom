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

-- v0.5.0 ---------------------------------------------------------------------------------
-- Profile stats (achievements are worked out from these).
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS favs_received int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS favs_given int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS backed_winners int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS reactions_received int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS crowd_wins int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS cards_written int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS purchases int NOT NULL DEFAULT 0;
ALTER TABLE profiles ADD COLUMN IF NOT EXISTS play_ms bigint NOT NULL DEFAULT 0;

-- 18+ packs (off by default in public rooms), and packs hidden after enough reports.
ALTER TABLE packs ADD COLUMN IF NOT EXISTS nsfw boolean NOT NULL DEFAULT false;
ALTER TABLE packs ADD COLUMN IF NOT EXISTS hidden boolean NOT NULL DEFAULT false;
ALTER TABLE rooms ADD COLUMN IF NOT EXISTS nsfw boolean NOT NULL DEFAULT false;

-- Audience: people watching a room by link, without a seat. Live-queried (sealed per audience id).
CREATE TABLE IF NOT EXISTS room_audience (
  room_id uuid NOT NULL REFERENCES rooms (id) ON DELETE CASCADE,
  id uuid NOT NULL DEFAULT gen_random_uuid(),
  token_hash text NOT NULL,
  joined_at timestamptz NOT NULL DEFAULT now(),
  last_seen timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (room_id, id)
);

-- Winning rounds, for the hall of fame. Kept after the room is gone.
CREATE TABLE IF NOT EXISTS hall_of_fame (
  id bigserial PRIMARY KEY,
  room_id uuid NOT NULL,
  round int NOT NULL,
  prompt text NOT NULL,
  answers text[] NOT NULL,
  winner_id uuid, -- null for bots
  winner_name text NOT NULL,
  judge_name text NOT NULL,
  favourites int NOT NULL DEFAULT 0,
  reactions int NOT NULL DEFAULT 0,
  crowd int NOT NULL DEFAULT 0,
  nsfw boolean NOT NULL DEFAULT false,
  hidden boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (room_id, round, created_at)
);
CREATE INDEX IF NOT EXISTS hall_rank_idx ON hall_of_fame (created_at DESC);
CREATE INDEX IF NOT EXISTS hall_winner_idx ON hall_of_fame (winner_id);
CREATE INDEX IF NOT EXISTS hall_room_idx ON hall_of_fame (room_id);

-- Reports of player-written content: custom cards, packs, hall of fame entries.
CREATE TABLE IF NOT EXISTS reports (
  id bigserial PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('card', 'pack', 'hall')),
  target text NOT NULL, -- card text, pack id, or hall of fame id
  room_id uuid,
  reporter uuid NOT NULL,
  reason text NOT NULL DEFAULT '',
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (kind, target, reporter)
);

-- Sound packs: music packs (a private room's music: uploaded tracks, or a YouTube playlist) and
-- soundboard packs (short clips). Files live in object storage (bucket "sounds"); rows here.
CREATE TABLE IF NOT EXISTS sound_packs (
  id text PRIMARY KEY,
  kind text NOT NULL CHECK (kind IN ('music', 'board')),
  owner_id uuid,
  owner_name text,
  name text NOT NULL,
  description text NOT NULL DEFAULT '',
  is_public boolean NOT NULL DEFAULT false,
  is_official boolean NOT NULL DEFAULT false,
  hidden boolean NOT NULL DEFAULT false,
  youtube jsonb, -- {kind: "playlist" | "video", id}
  file_count int NOT NULL DEFAULT 0,
  bytes bigint NOT NULL DEFAULT 0,
  play_count int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sound_packs_owner_idx ON sound_packs (owner_id);
CREATE INDEX IF NOT EXISTS sound_packs_public_idx ON sound_packs (kind, is_public, play_count DESC);
CREATE TABLE IF NOT EXISTS sound_files (
  id bigserial PRIMARY KEY,
  pack_id text NOT NULL REFERENCES sound_packs (id) ON DELETE CASCADE,
  name text NOT NULL,
  object_key text NOT NULL UNIQUE,
  mime text NOT NULL,
  bytes int NOT NULL,
  duration real NOT NULL DEFAULT 0,
  ready boolean NOT NULL DEFAULT false, -- true once the upload is checked
  position int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS sound_files_pack_idx ON sound_files (pack_id, position);
-- reports can be about sound packs too
ALTER TABLE reports DROP CONSTRAINT IF EXISTS reports_kind_check;
ALTER TABLE reports ADD CONSTRAINT reports_kind_check CHECK (kind IN ('card', 'pack', 'hall', 'sound'));
-- the official music pack
INSERT INTO sound_packs (id, kind, name, description, is_public, is_official, youtube)
VALUES ('sp_officialmix01', 'music', 'Party Mix', 'A ready-made playlist for your room.', true, true,
        '{"kind": "playlist", "id": "PL7aKM3QWuS4VJXHaotCLrEBpGwuKwSaRQ"}')
ON CONFLICT (id) DO NOTHING;
