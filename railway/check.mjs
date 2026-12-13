// Railway wrapper: can EverShop reach its database, and does it have an admin yet?
// Prints one line "state=<word> admins=<n> detail=<text>" and exits:
//   0 ok, 10 wrong password/user, 11 database missing, 12 unreachable, 13 other error.

import { createRequire } from 'module';

// Resolve EverShop's own packages from /app/node_modules (this file lives outside /app).
const require = createRequire('/app/package.json');
const pg = require('pg');

// Same SSL rules as EverShop's lib/postgres/connection.js (minus client certificates).
const mode = process.env.DB_SSLMODE;
const ssl = ['require', 'prefer', 'verify-ca', 'verify-full'].includes(mode)
  ? { rejectUnauthorized: true }
  : mode === 'no-verify' ? { rejectUnauthorized: false } : false;

const client = new pg.Client({
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT || 5432),
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  ssl,
  connectionTimeoutMillis: 8000
});

function out(state, code, detail, admins = -1) {
  process.stdout.write(`state=${state} admins=${admins} detail=${String(detail || '').replace(/\s+/g, ' ').slice(0, 300)}\n`);
  process.exit(code);
}

try {
  await client.connect();
} catch (e) {
  const c = e.code || '';
  if (c === '28P01' || c === '28000') out('auth', 10, e.message);
  if (c === '3D000') out('nodb', 11, e.message);
  if (['ECONNREFUSED', 'ENOTFOUND', 'EAI_AGAIN', 'ETIMEDOUT', 'EHOSTUNREACH', 'ECONNRESET', '57P03'].includes(c) ||
      /timeout|terminated/i.test(e.message)) out('unreachable', 12, `${c} ${e.message}`);
  out('error', 13, `${c} ${e.message}`);
}

try {
  const t = await client.query("SELECT to_regclass('public.admin_user') IS NOT NULL AS t");
  let admins = 0;
  if (t.rows[0].t) {
    const r = await client.query('SELECT count(*)::int AS n FROM admin_user');
    admins = r.rows[0].n;
  }
  await client.end();
  out('ok', 0, '', admins);
} catch (e) {
  out('error', 13, `${e.code || ''} ${e.message}`);
}
