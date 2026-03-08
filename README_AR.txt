هذه الحزمة تحتوي على:

1) fix_proxmox_nic_names.sh
- يثبت أسماء منافذ الشبكة بالـ MAC
- يربط vmbr0 على lan0
- يزيل net.ifnames=0 و biosdevname=0 إن وجدت

2) setup_proxmox_gpu_passthrough.sh
- يكتشف كل بطاقات GPU
- يطلب منك اختيار بطاقة واحدة تبقى للهوست/TinyPilot
- يربط بقية البطاقات ومعها HDMI audio إلى vfio-pci

3) install_proxmox_fixes.sh
- مثبت تفاعلي يتيح لك تشغيل واحد من السكربتين أو الاثنين

الاستخدام:
chmod +x *.sh
./install_proxmox_fixes.sh

مهم:
- شغّل سكربت الـ GPU من TinyPilot أو كونسول مباشر
- بعد كل سكربت ستحتاج reboot
- النسخ الاحتياطية تحفظ في /root/proxmox-fix-backups/
