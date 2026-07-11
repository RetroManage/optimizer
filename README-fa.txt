بسته نهایی بهینه‌سازی Xray و Docker

پورت‌های رزرو شده:
22,80,443,2053,2083,2087,2096,7982,8080,8443,8880,9443,11000,52050,52051

فایل‌ها:
- xray-node-optimize.sh
- docker-nofile-optimize.sh
- run-exact.sh
- SHA256SUMS

اجرا به‌صورت یکجا:
  unzip xray-node-optimize-package.zip
  cd xray-node-optimize-package
  chmod +x run-exact.sh
  sudo ./run-exact.sh

توجه:
- run-exact.sh همان ترتیب اجرای دستورات ارسالی شما را حفظ می‌کند.
- تنها تغییر داخل اسکریپت Xray، افزایش فهرست RESERVED_PORTS است.
- اسکریپت Docker بدون تغییر محتوایی نگه داشته شده است.
