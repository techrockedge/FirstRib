#!/bin/sh 

swaymsg input type:touchpad events enabled
    notify-send -u normal 'Touchpad' 'Enabled' -i input-touchpad
