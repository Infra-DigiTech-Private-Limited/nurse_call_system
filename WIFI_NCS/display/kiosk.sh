xsetroot -solid black
xset s off
xset -dpms
xset s noblank
sleep 2
feh --bg-scale /usr/share/plymouth/themes/pix/splash.png
sleep 1
chromium-browser --autoplay-policy=no-user-gesture-required --incognito --kiosk file:///home/digitech/WIFI_NCS/display/start.html
