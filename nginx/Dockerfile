FROM nginx:alpine

# 複製 Nginx 設定檔
COPY nginx/default.conf /etc/nginx/conf.d/default.conf

# 複製前端靜態檔案
COPY frontend/ /usr/share/nginx/html/

# 設定正確的權限
RUN chmod -R 755 /usr/share/nginx/html && \
    chown -R nginx:nginx /usr/share/nginx/html
