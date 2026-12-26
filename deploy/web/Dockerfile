FROM nginx:1.27-alpine

# Remove a configuração padrão e instala a configuração SPA do ContaCerta
RUN rm -f /etc/nginx/conf.d/default.conf
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copia o build estático gerado por `flutter build web --release`
# (copie `build/web` para `deploy/web/dist` antes de construir a imagem)
COPY dist/ /usr/share/nginx/html/

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1/healthz || exit 1
