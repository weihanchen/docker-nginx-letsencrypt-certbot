#!/bin/bash

echo "=========================================="
echo "  HTTPS Demo 完整清理腳本"
echo "=========================================="
echo ""
echo "這個腳本將會："
echo "1. 註銷 Let's Encrypt 憑證"
echo "2. 停止並移除所有容器"
echo "3. 刪除 Docker 映像檔"
echo "4. 清除憑證檔案和掛載資料"
echo "5. 重置 Nginx 配置為初始版本"
echo "6. 重置 init-letsencrypt.sh 的設定為預設值"
echo ""
read -p "確定要繼續嗎？(y/N) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]
then
    echo "已取消清理"
    exit 1
fi

# 從 init-letsencrypt.sh 讀取域名
if [ -f "init-letsencrypt.sh" ]; then
    DOMAIN=$(grep '^DOMAIN=' init-letsencrypt.sh | cut -d'"' -f2)
    if [ -z "$DOMAIN" ]; then
        echo "⚠️  無法從 init-letsencrypt.sh 讀取域名，使用預設值"
        DOMAIN="myapp.duckdns.org"
    fi
else
    echo "⚠️  找不到 init-letsencrypt.sh，使用預設域名"
    DOMAIN="myapp.duckdns.org"
fi

echo ""
echo "偵測到的域名：$DOMAIN"

echo ""
echo "### 步驟 1: 註銷 Let's Encrypt 憑證"
# 檢查憑證目錄是否存在且不為空（certbot 以 root 建立，需要特殊檢查）
CERT_EXISTS=false
if [ -d "certbot/conf/live" ]; then
    # 使用 docker 來檢查目錄內容（避免權限問題）
    if docker run --rm -v "$(pwd)/certbot/conf:/conf" alpine sh -c "[ -n \"\$(ls -A /conf/live 2>/dev/null)\" ]" 2>/dev/null; then
        CERT_EXISTS=true
    fi
fi

if [ "$CERT_EXISTS" = true ]; then
    echo "正在註銷憑證 $DOMAIN ..."
    docker compose run --rm --entrypoint "" certbot certbot revoke \
        --cert-path /etc/letsencrypt/live/$DOMAIN/fullchain.pem \
        --delete-after-revoke

    if [ $? -eq 0 ]; then
        echo "✅ 憑證已成功註銷並刪除"
    else
        echo "⚠️  憑證註銷失敗（可能已經不存在或已過期），將繼續清理..."
    fi
else
    echo "⏭️  找不到憑證，跳過註銷"
fi

echo ""
echo "### 步驟 2: 停止並移除所有容器"
docker compose down -v
echo "✅ 容器已停止並移除"

echo ""
echo "### 步驟 3: 刪除 Docker 映像檔"
docker rmi https-demo-nginx https-demo-backend 2>/dev/null || echo "⚠️  部分映像檔不存在，已跳過"
echo "✅ Docker 映像檔已刪除"

echo ""
echo "### 步驟 4: 清除憑證檔案和掛載資料"
if [ -d "certbot" ]; then
    echo "正在清除 certbot/ 目錄..."
    # 方法 1: 嘗試使用 Docker 刪除（避免 sudo 問題）
    if docker run --rm -v "$(pwd)/certbot:/certbot" alpine sh -c "rm -rf /certbot/*" 2>/dev/null; then
        rm -rf certbot/ 2>/dev/null
        if [ ! -d "certbot" ]; then
            echo "✅ certbot/ 目錄已刪除"
        else
            echo "✅ certbot/ 內容已清空"
        fi
    else
        # 方法 2: 嘗試一般刪除
        if rm -rf certbot/ 2>/dev/null; then
            echo "✅ certbot/ 目錄已刪除"
        else
            # 提示需要手動清理
            echo "⚠️  部分檔案需要 root 權限才能刪除"
            echo "    請手動執行: sudo rm -rf certbot/"
        fi
    fi
else
    echo "⏭️  certbot/ 目錄不存在，已跳過"
fi

echo ""
echo "### 步驟 5: 重置 Nginx 配置為初始版本"
cat > nginx/default.conf <<'EOF'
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
EOF
echo "✅ Nginx 配置已重置為 HTTP 版本"

echo ""
echo "### 步驟 6: 重置 init-letsencrypt.sh 的設定為預設值"
if [ -f "init-letsencrypt.sh" ]; then
    sed -i 's/^DOMAIN=.*/DOMAIN="myapp.duckdns.org"/' init-letsencrypt.sh
    sed -i 's/^EMAIL=.*/EMAIL="your-email@example.com"/' init-letsencrypt.sh
    echo "✅ init-letsencrypt.sh 已重置為預設值"
else
    echo "⚠️  找不到 init-letsencrypt.sh"
fi

echo ""
echo "=========================================="
echo "  清理完成！"
echo "=========================================="
echo ""
echo "已清理的項目："
echo "  - Let's Encrypt 憑證（已註銷）"
echo "  - Docker 容器和 volumes"
echo "  - Docker 映像檔"
echo "  - 憑證檔案（certbot/）"
echo "  - Nginx 配置（已重置）"
echo "  - init-letsencrypt.sh 設定（已重置）"
echo ""
echo "保留的項目："
echo "  - 原始碼檔案（frontend/, backend/, nginx/）"
echo "  - compose.yml"
echo "  - README.md"
echo ""
echo "專案已重置為初始狀態，可以重新開始教學！"
echo ""
echo "如需完全刪除專案，請手動執行："
echo "  cd .. && rm -rf https-demo/"
