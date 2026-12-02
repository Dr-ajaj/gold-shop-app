#!/usr/bin/env bash
# Applies every migration to a throwaway local Postgres (16+) and runs the
# scenario tests. Never points at the real project.
#   PGHOST=/tmp/pg PGPORT=5499 PGUSER=postgres supabase/tests/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
P="psql -v ON_ERROR_STOP=1 -q"
$P -d postgres -c "drop database if exists gold_shop_test" -c "create database gold_shop_test"
$P -d gold_shop_test -f supabase/tests/stub_supabase.sql
for f in supabase/migrations/*.sql; do $P -d gold_shop_test -f "$f" >/dev/null; done
$P -d gold_shop_test -f supabase/tests/v100_invites_min_build.sql | grep -E "ALL OK|ok [0-9A-Z]{5}"
