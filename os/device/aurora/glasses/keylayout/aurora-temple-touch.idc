# Aurora temple touchpad (IQS7211E). In mouse mode the driver reports
# relative X/Y, BTN_LEFT/BTN_RIGHT and wheel events, so Android shows a mouse
# cursor; BTN_RIGHT (two-finger tap) is Back. In dpad mode it reports the keys
# in aurora-temple-touch.kl and Android navigates by focus, like a TV remote.
# Switch with: echo mouse|dpad > /sys/bus/i2c/drivers/aurora-temple-touch/<bus>-0056/mode
device.internal = 1
cursor.mode = pointer
keyboard.layout = aurora-temple-touch
keyboard.orientationAware = 0
