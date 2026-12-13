// Railway wrapper: create the first admin from ADMIN_EMAIL / ADMIN_PASSWORD / ADMIN_FULLNAME,
// only while the admin_user table is empty. One INSERT ... WHERE NOT EXISTS, so it can never
// add a second admin, overwrite one, or touch a storefront customer (those live in `customer`).
// EverShop's own `evershop user:create` upserts on email and would reset an existing admin's
// password on every boot, which is why it isn't used. Same bcrypt cost (10) as EverShop.
import { createRequire } from 'module';

// Resolve EverShop's own packages from /app/node_modules (this file lives outside /app).
const require = createRequire('/app/package.json');
const bcrypt = require('bcryptjs');
const pg = require('pg');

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

const email = (process.env.ADMIN_EMAIL || '').trim();
const password = process.env.ADMIN_PASSWORD || '';
const name = (process.env.ADMIN_FULLNAME || '').trim() || 'Admin';

await client.connect();
const r = await client.query(
  `INSERT INTO admin_user (status, email, password, full_name)
   SELECT true, $1, $2, $3
   WHERE NOT EXISTS (SELECT 1 FROM admin_user)
   RETURNING admin_user_id`,
  [email, bcrypt.hashSync(password, bcrypt.genSaltSync(10)), name]
);
await client.end();
console.log(r.rowCount ? `[railway] created the admin account ${email}` : '[railway] an admin account already exists; left it alone');
