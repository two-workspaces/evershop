# Deploy and Host EverShop on Railway

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/evershop-server?referralCode=sLjDXb&utm_medium=integration&utm_source=button&utm_campaign=evershop)

[EverShop](https://github.com/evershopcommerce/evershop) is an open-source e-commerce platform built with Node.js, React and GraphQL: a storefront with products, variants, categories and collections, cart and checkout with Stripe, PayPal or cash on delivery, customer accounts, coupons, taxes and shipping zones, and an admin panel for orders, shipments, content pages, a blog and page building. This template runs the official image, pinned to a release, on its own Postgres, and creates your admin account on the first boot.

## About Hosting EverShop

- **Yours from the first second.** EverShop has no web installer: its admin account normally comes from a command line. Here it is created from `ADMIN_EMAIL` and the generated `ADMIN_PASSWORD` on the first boot, before anyone can reach the admin panel, and the template never creates a second admin or changes an existing one.
- **Two services.** EverShop (the store, its event worker and its scheduler) and Postgres, which holds the catalogue, customers, orders and sessions. Uploaded product images, files served from the site root and EverShop's config folder sit on a volume, so everything survives redeploys and upgrades.
- **Secrets generated.** The session cookie secret, the four token secrets behind admin and customer sign-in, the order-tracking and cart-recovery link secrets, the admin password and the Postgres password are generated at deploy. EverShop's built-in session secret is a public default; the template replaces it.
- **Rate limits per visitor.** EverShop limits sign-in attempts (8 per 15 minutes) and page and API requests per IP. The template tells it how many proxies Railway puts in front, so the limits apply to each visitor instead of one shared bucket that a stranger could fill.
- **A clear page instead of a crash loop.** If a secret is missing, the store address is malformed, Postgres is unreachable or the service has too little memory, the domain shows a page that says what to fix.

## Common Use Cases

- An online shop for physical products with variants, stock and shipping zones
- A small brand store taking card payments with Stripe or PayPal
- A catalogue with cash on delivery for local sales
- A headless commerce backend: EverShop's GraphQL and REST APIs behind your own frontend

## Dependencies for EverShop Hosting

- Postgres (included)
- A Stripe or PayPal account to take card payments (optional: cash on delivery works without one)

### Deployment Dependencies

- [EverShop on GitHub](https://github.com/evershopcommerce/evershop)
- [EverShop documentation](https://evershop.io/docs/development/getting-started/introduction)
- [Template source on GitHub](https://github.com/two-workspaces/evershop)

### Implementation Details

**Sign in.** Wait for the first deploy (the first boot creates the database tables, well under a minute), open the EverShop service's domain followed by `/admin` and sign in with `ADMIN_EMAIL` and `ADMIN_PASSWORD` from its **Variables** tab. These two are read only while the database has no admin: editing them later has no effect.

**Change the admin password.** EverShop's admin panel has no password change, and its own `user:changePassword` command fails in this release, so the template ships one. From your machine, with the Railway CLI linked to this project: `railway ssh --service EverShop`, then `node /usr/local/share/railway/admin-password.mjs you@example.com 'new-password'` (12 or more characters).

**Set up the store.** In the admin panel open **Settings**: store name, address, currency and time zone under **Store**, then **Payment** (Stripe keys, PayPal client ID, or cash on delivery), **Shipping** zones and **Tax** classes. Products are added under **Catalog**; images you upload are stored on the volume.

**Customers.** The storefront lets visitors create customer accounts and check out, as any shop does. Customer accounts can't open the admin panel.

**Email.** The official image has no email service, so order confirmations and password-reset emails are not sent: EverShop logs "No email service registered" instead. Sending needs one of EverShop's email extensions (Resend or SendGrid, which send over HTTPS) added to an image of your own. Railway opens outbound SMTP on the Pro plan only.

**Custom domain.** Add it to the EverShop service, set `EVERSHOP_HOME_URL` to `https://your-domain` and redeploy. If you put another proxy such as Cloudflare in front, set `TRUST_PROXY_HOPS=3` so rate limits still see each visitor.

**Config files.** EverShop's config folder is on the volume (`/data/config`, linked as `/app/config`). `default.json` there takes EverShop's own settings; `custom-environment-variables.json` is rewritten on every boot so the session secret comes from `COOKIE_SECRET`.

**Memory.** EverShop runs three Node.js processes (the store, its event worker and its scheduler). Measured on Railway with each service capped at 0.5 GB and one vCPU: the store sits at about 0.25 GB at rest and peaked at 0.36 GB while serving 1,100 storefront, image and admin requests at 48 at a time, all answered; Postgres stays around 0.1 GB. Both fit the 0.5 GB per-service limit of Railway's Free plan. Below 400 MB the store shows what to change instead of being killed.

**Upgrades.** The template pins an EverShop release. Each new release is tested and pushed to the template's repository, and Railway offers it to your deploys as an update; EverShop runs any new migrations on its next boot.

## Why Deploy EverShop on Railway?

Railway is a singular platform to deploy your infrastructure stack. Railway will host your infrastructure so you don't have to deal with configuration, while allowing you to vertically and horizontally scale it.

By deploying EverShop on Railway, you are one step closer to supporting a complete full-stack application with minimal burden. Host your servers, databases, AI agents, and more on Railway.

---

EverShop is a trademark of its owners; this is an independent community template, not an official EverShop product. EverShop is licensed under GPL-3.0; the template's own files are MIT.
