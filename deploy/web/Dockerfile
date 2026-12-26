FROM nginx:1.27-alpine

# Remove configuração padrão e instala apenas o servidor estático + fallback SPA
RUN rm -f /etc/nginx/conf.d/default.conf /docker-entrypoint.d/10-listen-on-ipv6-by-default.sh
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copia o build estático gerado por `flutter build web --release`
# (no CI/CD ou manualmente: copie `build/web` para `deploy/web/dist`)
COPY dist/ /usr/share/nginx/html/

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1/healthz || exit 1

# Executa o Nginx diretamente (compatível com filesystem read_only: true)
ENTRYPOINT []
CMD ["nginx", "-g", "daemon off;"]
