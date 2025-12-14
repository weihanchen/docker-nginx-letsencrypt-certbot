# 從零開始建立 HTTPS 服務

使用 Docker Compose + Let's Encrypt 快速建立具有 SSL/TLS 加密的 Web 應用程式。

## 專案架構

```
https-demo/
├── backend/              # Flask API 後端
├── frontend/            # 靜態網頁前端
├── nginx/               # Nginx 反向代理
├── certbot/             # SSL 憑證存放（此目錄會在執行時自動建立）
├── compose.yml          # Docker Compose 配置
├── init-letsencrypt.sh  # 憑證申請腳本
├── cleanup.sh           # 清理腳本
└── .gitignore           # Git 忽略清單
```

**重要說明**：
- `certbot/` 目錄包含 SSL 憑證和私鑰，**已加入 .gitignore**，不應上傳到 Git
- 此目錄會在執行 `init-letsencrypt.sh` 時自動建立

## 快速開始

### 前置準備

- Docker 和 Docker Compose
- 一台有公開 IP 的伺服器（VPS 或雲端主機）
- 10 分鐘時間

---

## 步驟一：建立基礎服務（HTTP）

### 1.1 後端服務

建立 `backend/app.py`：

```python
from flask import Flask
app = Flask(__name__)

@app.route("/api")
def api():
    return "ok my https success"

app.run(host="0.0.0.0", port=5000)
```

建立 `backend/Dockerfile`：

```dockerfile
FROM python:3.11-slim
WORKDIR /app
RUN pip install flask
COPY app.py .
CMD ["python", "app.py"]
```

### 1.2 前端服務

建立 `frontend/index.html`：

```html
<!DOCTYPE html>
<html>
<body>
  <h1>HTTPS Demo</h1>
  <p id="result">Loading...</p>

  <script>
    fetch('/api')
      .then(res => res.text())
      .then(text => {
        document.getElementById('result').innerText = text
      })
      .catch(() => {
        document.getElementById('result').innerText = 'API error'
      })
  </script>
</body>
</html>
```

### 1.3 Nginx 配置（HTTP 版）

建立 `nginx/default.conf`：

```nginx
server {
    listen 80;
    server_name localhost;

    # Let's Encrypt 憑證驗證路徑（申請憑證時必需）
    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        root /usr/share/nginx/html;
        index index.html;
    }

    location /api {
        proxy_pass http://backend:5000;
    }
}
```

建立 `nginx/Dockerfile`：

```dockerfile
FROM nginx:alpine

# 複製 Nginx 設定檔
COPY nginx/default.conf /etc/nginx/conf.d/default.conf

# 複製前端靜態檔案到容器內（避免權限問題）
COPY frontend/ /usr/share/nginx/html/

# 設定正確的權限
RUN chmod -R 755 /usr/share/nginx/html && \
    chown -R nginx:nginx /usr/share/nginx/html
```

**為什麼用 COPY 而不是 volume？**
- ✅ 避免不同作業系統的檔案權限問題
- ✅ 保證環境一致性，學員不會遇到 403 Forbidden 錯誤
- ⚠️ 修改檔案後需要重建：`docker compose build nginx`

### 1.4 Docker Compose 配置

建立 `compose.yml`：

```yaml
services:
  backend:
    build: ./backend

  nginx:
    build:
      context: .
      dockerfile: nginx/Dockerfile
    ports:
      - "8888:80"    # HTTP port
    depends_on:
      - backend
```

### 1.5 啟動測試

```bash
# 建置並啟動
docker compose up -d

# 查看狀態
docker compose ps

# 測試訪問
curl http://localhost:8888
```

開啟瀏覽器訪問 `http://your-server-ip:8888`，應該看到前端頁面。

---

## 步驟二：設定 DuckDNS 免費域名

Let's Encrypt 需要一個有效的域名才能簽發 SSL 憑證。

### 2.1 註冊並設定

1. 前往 https://www.duckdns.org/
2. 使用 GitHub/Google 帳號登入
3. 建立一個子域名，例如：`myapp.duckdns.org`
4. 在 **current ip** 欄位填入您的伺服器公開 IP
5. 點擊 **update ip** 按鈕

### 2.2 驗證域名

```bash
# 確認域名指向正確的 IP
nslookup myapp.duckdns.org
```

### 2.3 更新 Nginx 配置

修改 `nginx/default.conf` 的 `server_name`：

```nginx
server {
    listen 80;
    server_name myapp.duckdns.org;  # 改成你的域名

    # Let's Encrypt 憑證驗證路徑（申請憑證時必需）
    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    location / {
        root /usr/share/nginx/html;
        index index.html;
    }

    location /api {
        proxy_pass http://backend:5000;
    }
}
```

重新建置：
```bash
docker compose build nginx
docker compose up -d
```

測試訪問 `http://myapp.duckdns.org:8888`

### 關於 IP 更新

**固定 IP（VPS/雲端主機）**：設定一次即可，不需要自動更新

**動態 IP（家用網路）**：需要定期更新，可使用 cron job：
```bash
# 每 5 分鐘更新一次
*/5 * * * * curl "https://www.duckdns.org/update?domains=myapp&token=YOUR_TOKEN&ip=" >/dev/null 2>&1
```

---

## 步驟三：啟用 HTTPS（Let's Encrypt + Certbot）

### 3.1 HTTPS 運作原理

```
┌─────────────┐                    ┌─────────────┐
│   瀏覽器     │ ←── 加密連線 ──→  │   Nginx     │
│  (Client)   │    (SSL/TLS)      │  (Server)   │
└─────────────┘                    └─────────────┘
                                          ↓
                                   ┌─────────────┐
                                   │ SSL 憑證     │
                                   │ (Let's      │
                                   │  Encrypt)   │
                                   └─────────────┘
```

**Let's Encrypt**：免費的憑證授權機構（CA），提供 90 天有效期的 SSL 憑證

**Certbot**：自動化工具，負責：
- 向 Let's Encrypt 申請憑證
- 驗證您擁有該域名
- 自動續期憑證（每 90 天）

### 3.2 憑證申請流程

```
1. Certbot 向 Let's Encrypt 發起申請
   └─> "我想為 myapp.duckdns.org 申請憑證"

2. Let's Encrypt 發出挑戰（Challenge）
   └─> "請在你的網站 http://myapp.duckdns.org/.well-known/acme-challenge/XXX
        放置一個特定檔案來證明你擁有這個域名"

3. Certbot 自動建立驗證檔案
   └─> 放在 /var/www/certbot/.well-known/acme-challenge/XXX

4. Let's Encrypt 驗證
   └─> 訪問你的網站，確認檔案存在且內容正確

5. 驗證成功，簽發憑證
   └─> 憑證檔案存放在 /etc/letsencrypt/live/myapp.duckdns.org/
       ├── fullchain.pem  (完整憑證鏈，給 Nginx 使用)
       ├── privkey.pem    (私鑰，絕對保密！)
       ├── cert.pem       (網站憑證)
       └── chain.pem      (中間憑證)
```

**重要觀念**：

- **HTTP (Port 80/8888) 的作用**：Let's Encrypt 必須透過 HTTP 訪問 `/.well-known/acme-challenge/` 來驗證域名所有權
- **為什麼不能只用 HTTPS**：在還沒有憑證之前，無法啟用 HTTPS，所以需要先用 HTTP 完成驗證
- **驗證完成後**：HTTP 可以設定為自動重定向到 HTTPS

### 3.3 準備 Certbot 目錄

```bash
# 建立憑證存放目錄
mkdir -p certbot/conf certbot/www
chmod -R 755 certbot
```

### 3.4 更新 Docker Compose（加入 Certbot）

修改 `compose.yml`：

```yaml
services:
  backend:
    build: ./backend

  nginx:
    build:
      context: .
      dockerfile: nginx/Dockerfile
    ports:
      - "8888:80"    # HTTP（用於 Let's Encrypt 驗證 + 重定向）
      - "8889:443"   # HTTPS（加密連線）
    volumes:
      # 掛載憑證目錄（憑證需要持久化儲存）
      - ./certbot/conf:/etc/letsencrypt
      - ./certbot/www:/var/www/certbot
    depends_on:
      - backend

  certbot:
    image: certbot/certbot
    volumes:
      - ./certbot/conf:/etc/letsencrypt
      - ./certbot/www:/var/www/certbot
    # 每 12 小時檢查憑證是否需要續期
    entrypoint: "/bin/sh -c 'trap exit TERM; while :; do certbot renew; sleep 12h & wait $${!}; done;'"
```

**為什麼憑證要用 volume？**
- 憑證需要在容器重啟後保留
- Certbot 和 Nginx 需要共享憑證檔案

**為什麼需要開放兩個 port？**
- **Port 8888 (HTTP)**：Let's Encrypt 驗證時會訪問 `http://myapp.duckdns.org/.well-known/acme-challenge/`，這個請求必須能夠成功
- **Port 8889 (HTTPS)**：正式的加密服務入口

### 3.5 申請 SSL 憑證

#### 方法一：使用一鍵腳本（推薦）

建立 `init-letsencrypt.sh`：

```bash
#!/bin/bash

# 設定您的域名和 Email
DOMAIN="myapp.duckdns.org"
EMAIL="your-email@example.com"

echo "### 啟動 Nginx（HTTP 模式）..."
docker compose up -d nginx

echo "### 等待 Nginx 啟動..."
sleep 5

echo "### 申請 Let's Encrypt 憑證..."
docker compose run --rm --entrypoint "" certbot certbot certonly --webroot \
  --webroot-path=/var/www/certbot \
  --email $EMAIL \
  --agree-tos \
  --no-eff-email \
  -d $DOMAIN

if [ $? -eq 0 ]; then
  echo "### 憑證申請成功！"

  echo "### 重新建置並啟動所有服務（啟用 HTTPS）..."
  docker compose build nginx
  docker compose up -d

  echo "### 完成！"
  echo "### HTTP:  http://$DOMAIN:80  (會自動重定向到 HTTPS)"
  echo "### HTTPS: https://$DOMAIN:8889"
else
  echo "### 憑證申請失敗，請檢查："
  echo "1. 域名是否正確指向此伺服器 IP"
  echo "2. 防火牆是否開放 80 port"
  echo "3. Nginx 是否正常運行"
  echo "4. 是否能夠訪問 http://$DOMAIN"
fi
```

設定執行權限並執行：
```bash
chmod +x init-letsencrypt.sh

# 編輯腳本，填入你的域名和 Email
nano init-letsencrypt.sh

# 執行
./init-letsencrypt.sh
```

### 3.6 更新 Nginx 配置啟用 HTTPS

憑證申請成功後，編輯 `nginx/default.conf`，將 HTTP server 的 `location /` 改為重定向，並新增 HTTPS server 區塊：

```nginx
# HTTP 伺服器：處理 Let's Encrypt 驗證 + 重定向到 HTTPS
server {
    listen 80;
    server_name myapp.duckdns.org;

    # Let's Encrypt 憑證驗證路徑（必須使用 HTTP）
    location /.well-known/acme-challenge/ {
        root /var/www/certbot;
    }

    # 其他所有請求都重定向到 HTTPS
    location / {
        return 301 https://$host:8889$request_uri;
    }
}

# HTTPS 伺服器：處理加密連線
server {
    listen 443 ssl http2;
    server_name myapp.duckdns.org;

    # SSL 憑證檔案位置
    ssl_certificate /etc/letsencrypt/live/myapp.duckdns.org/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/myapp.duckdns.org/privkey.pem;

    # SSL 安全性設定
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_prefer_server_ciphers on;
    ssl_ciphers HIGH:!aNULL:!MD5;

    # 前端靜態檔案
    location / {
        root /usr/share/nginx/html;
        index index.html;
    }

    # 後端 API 反向代理
    location /api {
        proxy_pass http://backend:5000;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

**重要說明**：
- 保留原有的 HTTP server 區塊（用於 Let's Encrypt 驗證和續期）
- 將 HTTP 的 `location /` 改為重定向到 HTTPS
- 新增完整的 HTTPS server 區塊

重新建置並重啟：
```bash
docker compose build nginx
docker compose up -d
```

### 3.7 測試 HTTPS

1. 開啟瀏覽器訪問 `https://myapp.duckdns.org:8889`
2. 檢查瀏覽器網址列是否顯示鎖頭圖示
3. 點擊鎖頭可查看憑證資訊

測試自動重定向：
```bash
# HTTP 會自動跳轉到 HTTPS
curl -I http://myapp.duckdns.org:80
# 應該看到 301 Moved Permanently 和 Location: https://myapp.duckdns.org:8889
```

---

## 關於 Port 80 的重要說明

**重要**：Let's Encrypt 驗證**必須**透過標準 80 port 訪問 `http://myapp.duckdns.org/.well-known/acme-challenge/`

### 如果 port 80 被其他服務佔用

**建議做法**：申請憑證時暫時停止佔用 80 port 的服務

```bash
# 1. 停止佔用 port 80 的服務（例如其他 Nginx）
sudo systemctl stop nginx
# 或
docker stop <container-name>

# 2. 修改 compose.yml 使用標準 port 80
ports:
  - "80:80"      # 申請憑證階段使用標準 port

# 3. 執行腳本申請憑證
./init-letsencrypt.sh

# 4. 憑證申請成功後，改回自訂 port
ports:
  - "8888:80"
  - "8889:443"

# 5. 重新啟動此專案
docker compose up -d

# 6. 恢復原本的服務
sudo systemctl start nginx
```

**為什麼一定要用 port 80？**
- Let's Encrypt 的 HTTP-01 驗證方式硬性規定使用 port 80
- 無法使用其他 port（如 8888）
- 但只在申請和續期憑證時才需要，平時可以使用自訂 port

**替代方案**：使用 DNS 驗證（較複雜，不推薦新手使用）

---

## 憑證管理

### 查看憑證資訊

```bash
# 查看所有憑證
docker compose run --rm --entrypoint "" certbot certbot certificates

# 輸出範例：
# Certificate Name: myapp.duckdns.org
#   Domains: myapp.duckdns.org
#   Expiry Date: 2025-03-14 (VALID: 89 days)
```

### 手動續期

```bash
# Certbot 容器會自動續期，也可手動執行
docker compose run --rm --entrypoint "" certbot certbot renew

# 測試續期（不會真的續期）
docker compose run --rm --entrypoint "" certbot certbot renew --dry-run
```

### 憑證自動續期機制

```
Certbot 容器運作流程：
┌─────────────────────────────────────┐
│  每 12 小時執行一次                  │
│  ├─> 檢查憑證是否在 30 天內到期      │
│  ├─> 是：自動續期                   │
│  └─> 否：不做任何動作               │
└─────────────────────────────────────┘
```

憑證續期後，Nginx 會自動載入新憑證（無需重啟）。

---

## 常見問題排除

### Q1: 403 Forbidden 錯誤

**症狀**：訪問網站顯示 403 Forbidden

**原因**：Nginx 無法讀取前端檔案（權限問題）

**解決**：本教學使用 Dockerfile COPY 方式已避免此問題。如果仍遇到：
```bash
# 檢查容器內權限
docker exec https-demo-nginx-1 ls -la /usr/share/nginx/html/

# 應該顯示：drwxr-xr-x nginx nginx
```

### Q2: 憑證申請失敗 - 無法驗證域名

**常見原因**：

1. **域名解析錯誤**
```bash
# 檢查域名是否指向正確 IP
nslookup myapp.duckdns.org
```

2. **防火牆阻擋 port**
```bash
# 檢查防火牆
sudo ufw status

# 憑證申請時需要開放 80 或 8888
sudo ufw allow 8888/tcp
# HTTPS 服務需要開放 8889
sudo ufw allow 8889/tcp
```

3. **Nginx 未正常運行**
```bash
# 檢查容器狀態
docker compose ps

# 查看 Nginx 日誌
docker compose logs nginx
```

4. **使用非標準 port（8888）無法驗證**

Let's Encrypt 預設只會訪問 `http://domain:80`，不會訪問 `:8888`

**解決方法**：申請憑證時臨時使用 port 80
```yaml
# 憑證申請階段的 compose.yml
ports:
  - "80:80"      # 使用標準 port

# 申請完成後改回
ports:
  - "8888:80"
  - "8889:443"
```

5. **申請次數超過限制**

Let's Encrypt 限制：每個域名每週最多申請 5 次

**解決方法**：使用測試環境（staging）
```bash
docker compose run --rm --entrypoint "" certbot certbot certonly --webroot \
  --webroot-path=/var/www/certbot \
  --staging \
  --email your-email@example.com \
  --agree-tos \
  -d myapp.duckdns.org
```

測試成功後，刪除測試憑證，申請正式憑證：
```bash
# 刪除測試憑證
docker compose run --rm --entrypoint "" certbot certbot delete --cert-name myapp.duckdns.org
# 申請正式憑證（移除 --staging）
```

### Q3: 修改前端檔案後看不到變化

**原因**：檔案已打包進 Docker 映像檔

**解決**：
```bash
docker compose build nginx
docker compose up -d
```

### Q4: ERR_SSL_VERSION_OR_CIPHER_MISMATCH

**原因**：SSL 配置問題或憑證未正確載入

**檢查**：
```bash
# 確認憑證檔案存在
ls -la certbot/conf/live/myapp.duckdns.org/

# 應該包含：
# - fullchain.pem
# - privkey.pem
# - cert.pem
# - chain.pem
```

---

## 安全性最佳實踐

### 1. 保護敏感檔案

**重要**：`certbot/` 目錄包含 SSL 憑證私鑰，**絕對不能上傳到 Git**！

本專案已包含 `.gitignore` 檔案，自動忽略：
- `certbot/` - SSL 憑證和私鑰
- `.env` - 環境變數檔案
- `*.backup` - 備份檔案

**驗證 .gitignore 是否正常運作**：
```bash
# 初始化 Git（如果尚未初始化）
git init

# 檢查狀態（certbot/ 不應該出現）
git status

# 正確的輸出應該不包含 certbot/
```

### 2. 啟用 HSTS（強制使用 HTTPS）

在 `nginx/default.conf` 的 HTTPS `server` 區塊加入：
```nginx
add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
```

### 3. 定期備份憑證

```bash
# 備份憑證目錄（注意：備份檔案也要妥善保管）
tar -czf certbot-backup-$(date +%Y%m%d).tar.gz certbot/conf

# 將備份移到安全位置（不要放在專案目錄）
mv certbot-backup-*.tar.gz ~/backups/
```

### 4. 監控憑證到期時間

```bash
# 設定每週檢查
echo "0 9 * * 1 docker compose run --rm --entrypoint \"\" certbot certbot certificates | mail -s 'SSL Certificate Status' your-email@example.com" | crontab -
```

### 5. 防火牆設定

```bash
# 只開放必要的 port
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow ssh
sudo ufw allow 8888/tcp   # HTTP
sudo ufw allow 8889/tcp   # HTTPS
sudo ufw enable
```

---

## Port 使用說明

本專案使用自訂 port 而非標準 port：

| 服務 | 容器內 port | 對外 port | 說明 |
|------|------------|----------|------|
| HTTP | 80 | 8888 | Let's Encrypt 驗證、重定向到 HTTPS |
| HTTPS | 443 | 8889 | 加密連線主要入口 |

**為什麼不用標準 port 80/443？**
- 標準 port 可能已被其他服務佔用
- 某些環境需要 root 權限才能使用 < 1024 的 port
- 可以在同一台伺服器運行多個 Web 服務

**注意事項**：
- Let's Encrypt 驗證時，建議臨時使用 port 80（見步驟 3.7）
- 完成驗證後可改回自訂 port
- 需要在防火牆開放對應 port

---

## 清理腳本

本專案是範例用途，完成學習後建議清理資源：
- ✅ **釋放系統資源**：Docker 容器和映像檔會佔用磁碟空間
- ✅ **避免憑證配額浪費**：Let's Encrypt 對每個域名有申請次數限制
- ✅ **安全考量**：移除測試用的憑證和配置

### 快速清理（使用腳本）- 推薦

```bash
# 執行自動清理腳本
./cleanup.sh
```

腳本會自動完成以下步驟：
1. 自動偵測域名並註銷 Let's Encrypt 憑證
2. 停止並移除所有容器
3. 刪除 Docker 映像檔
4. 清除憑證檔案和掛載資料
5. 重置 Nginx 配置為初始版本
6. 重置 init-letsencrypt.sh 的設定（DOMAIN 和 EMAIL）為預設值


## 參考資源

- [Let's Encrypt 官方文件](https://letsencrypt.org/docs/)
- [Certbot 使用指南](https://eff-certbot.readthedocs.io/)
- [DuckDNS 官方網站](https://www.duckdns.org/)
- [Nginx SSL 配置指南](https://nginx.org/en/docs/http/configuring_https_servers.html)
- [Docker Compose 文件](https://docs.docker.com/compose/)
- [💰 Docker 幫你 5 分鐘搞定免費 HTTPS！🤯 Let's Encrypt + Certbot 實戰手冊](https://vocus.cc/article/693e42d3fd89780001375ff7)