-- Runs once, the first time the pgvector database is created (empty
-- pgvector/data folder). Turns on vector search for the "vectors" database.
CREATE EXTENSION IF NOT EXISTS vector;
