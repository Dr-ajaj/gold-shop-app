#!/usr/bin/env bash
# Applies every migration to a throwaway local Postgres (16+) and runs each
# scenario test on a fresh database. Never points at the real project.
#   PGHOST=/tmp/pg PGPORT=5499 PGUSER=postgres supabase/tests/run.sh
# Migrations that need an extension the local server lacks (pg_cron / http
# for the min_build sync job, or a variable of its type) are skipped
# with a note.
set -euo pipefail
cd "$(dirname "$0")/../.."
P="psql -v ON_ERROR_STOP=1 -q"
for t in supabase/tests/v*.sql; do
  $P -d postgres -c "drop database if exists gold_shop_test" -c "create database gold_shop_test"
  $P -d gold_shop_test -f supabase/tests/stub_supabase.sql
  for f in supabase/migrations/*.sql; do
    missing=""
    exts="$(grep -oE "create extension if not exists [a-z_]+" "$f" | awk '{print $NF}' | tr '\n' ' ' || true)"
    case " $exts " in *" http "*) ;; *) grep -qE "extensions\.http_response" "$f" && exts="$exts http" ;; esac
    for ext in $exts; do
      [ "$($P -d gold_shop_test -tAc "select count(*) from pg_available_extensions where name = '$ext'")" = 1 ] || missing="$missing $ext"
    done
    if [ -n "$missing" ]; then echo "skip $(basename "$f") (no$missing)"; continue; fi
    $P -d gold_shop_test -f "$f" >/dev/null
  done
  # The scenarios before v199 meet a developer who needs no shop's yes; v199's
  # own test switches the yes back on; v201's (support chat sessions) likewise.
  $P -d gold_shop_test -c "do \$\$ begin if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shops' and column_name = 'support_consent') then alter table public.shops alter column support_consent set default false; update public.shops set support_consent = false; end if; if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'shops' and column_name = 'support_chat_sessions') then alter table public.shops alter column support_chat_sessions set default false; update public.shops set support_chat_sessions = false; end if; end \$\$"
  echo "== $(basename "$t")"
  $P -d gold_shop_test -f "$t" | grep -E "ALL OK|ok [0-9A-Z]{5}|ok CHECK"
done
