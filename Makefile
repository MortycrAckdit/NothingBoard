TARGET := iphone:clang:14.5:14.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = NothingLauncher
NothingLauncher_FILES = main.m AppDelegate.m
NothingLauncher_FRAMEWORKS = UIKit CoreGraphics CoreImage QuartzCore
NothingLauncher_CFLAGS = -fobjc-arc -fno-modules -Wno-deprecated-declarations
NothingLauncher_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
