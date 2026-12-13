// Railway wrapper: set an admin's password from a shell in the container.
//   node /usr/local/share/railway/admin-password.mjs EMAIL 'NEW-PASSWORD'
// EverShop has no password change in its admin panel, and its own
// `evershop user:changePassword` fails in 2.4.0 ("yargs.option is not a function").
import { createRequire } from 'module';

const require = createRequire('/app/package.json');
const bcrypt = require('bcryptjs');
const pg = require('pg');

const [email, password] = process.argv.slice(2);
if (!email || !password) {
  console.error("usage: node /usr/local/share/railway/admin-password.mjs EMAIL 'NEW-PASSWORD'");
  process.exit(2);
}
if (password.length < 12) {
  console.error('The password needs 12 or more characters.');
  process.exit(2);
}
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
  ssl
});
await client.connect();
const r = await client.query('UPDATE admin_user SET password = $1 WHERE lower(email) = lower($2) RETURNING email',
  [bcrypt.hashSync(password, bcrypt.genSaltSync(10)), email.trim()]);
await client.end();
if (!r.rowCount) {
  console.error(`No admin account has the email ${email}.`);
  process.exit(1);
}
console.log(`Password changed for ${r.rows[0].email}.`);
