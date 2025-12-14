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