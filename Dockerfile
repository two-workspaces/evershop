# EverShop from its official image (node:20-alpine with @evershop/evershop installed from npm
# and the storefront/admin bundles already built). Bump the tag to upgrade: the migrations run
# when the store starts.
FROM evershop/evershop:2.4.0

# Railway wrapper: checks, volume layout, first admin, notice page (see railway/entrypoint.sh).
COPY railway/ /usr/local/share/railway/
RUN chmod 0755 /usr/local/share/railway/entrypoint.sh \
 && node --check /usr/local/share/railway/check.mjs \
 && node --check /usr/local/share/railway/seed-admin.mjs \
 && node --check /usr/local/share/railway/notice.mjs \
 && node --check /usr/local/share/railway/admin-password.mjs

# Railway terminates TLS at its edge and adds one more hop to X-Forwarded-For
# ("client, edge"), so the client is the second address from the right. EverShop's
# rate limits (logins: 8 per 15 min) are per client IP and would otherwise share one
# bucket for every visitor. Variables override these.
ENV TRUST_PROXY_HOPS=2 \
    SUPPRESS_NO_CONFIG_WARNING=true \
    NODE_ENV=production

ENTRYPOINT ["/usr/local/share/railway/entrypoint.sh"]
CMD []
