# ContaCerta Web (PWA) — Deploy com Docker + Nginx

Este diretório empacota o build estático do **ContaCerta Web** (`flutter build web --release`) em um container Nginx mínimo (~15 MB de RAM, compatível com `arm64` / Oracle Cloud Free Tier).

Ele se conecta diretamente ao mesmo projeto Firebase (`gestao-de-contas-app`), mesma Geo API (`geo-api`) e mesmo Micro-Gateway OCI usados pelo aplicativo Android.

---

## 1. Gerar o build Web na sua máquina de desenvolvimento

Na raiz do repositório:

```bash
flutter build web --release
rm -rf deploy/web/dist
cp -r build/web deploy/web/dist
```

---

## 2. Enviar para a VPS Oracle e subir o container

Copie a pasta `deploy/web/` para a VPS (ex.: `~/contacerta-web`):

```bash
rsync -avz --delete deploy/web/ ubuntu@SEU_IP_VPS:~/contacerta-web/
```

Na VPS:

```bash
cd ~/contacerta-web
docker compose up -d --build
```

Teste localmente na VPS:

```bash
curl -I http://127.0.0.1:8095/healthz
# HTTP/1.1 200 OK
```

---

## 3. Configurar o domínio no Nginx Proxy Manager (NPM)

No painel do NPM, crie um novo **Proxy Host**:
- **Domain Names:** `contacerta.integrasistemas.tec.br` (ou o subdomínio de sua preferência)
- **Scheme:** `http`
- **Forward Hostname / IP:** `172.27.0.1` (ou o IP do host/container usado nos seus outros serviços)
- **Forward Port:** `8095`
- **SSL:** habilite Let's Encrypt + **Force SSL** + **HTTP/2 Support**

---

## 4. Passo único obrigatório no Firebase Console

Para que o **Login com Google** e o **Backup no Google Drive** funcionem na versão Web:

1. Acesse o **Firebase Console** → **Authentication** → **Settings** → **Authorized domains**.
2. Clique em **Add domain** e adicione o domínio onde o ContaCerta Web será servido (ex.: `contacerta.integrasistemas.tec.br`).
3. Caso use `geo-api` própria, atualize o container `geo-api` com o `deploy/geo-server/api/main.py` (que agora inclui cabeçalhos CORS) e, se desejar restringir a origem, defina `CORS_ORIGINS=https://contacerta.integrasistemas.tec.br` no `.env` do `contacerta-geo`.
4. Para anexos/recibos via Micro-Gateway OCI, certifique-se de que o proxy/gateway responda aos cabeçalhos CORS (`Access-Control-Allow-Origin`, `Authorization`, `Content-Type`, métodos `GET, PUT, DELETE, OPTIONS`).

---

## 5. Atualizar a versão Web após novas alterações

```bash
flutter build web --release
rm -rf deploy/web/dist && cp -r build/web deploy/web/dist
rsync -avz --delete deploy/web/ ubuntu@SEU_IP_VPS:~/contacerta-web/
ssh ubuntu@SEU_IP_VPS "cd ~/contacerta-web && docker compose up -d --build"
```
