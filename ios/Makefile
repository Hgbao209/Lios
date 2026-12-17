TARGET := iphone:clang:16.5:16.4
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LiOS

LiOS_FILES = $(wildcard Lios/*.swift)
LiOS_FRAMEWORKS = UIKit Foundation WebKit Network
LiOS_SWIFTFLAGS = -parse-as-library -O

include $(THEOS_MAKE_PATH)/application.mk

internal-application-all_::
	@rm -rf $(THEOS_OBJ_DIR)/LiOS.app/WebApp
	@cp -R Lios/WebApp $(THEOS_OBJ_DIR)/LiOS.app/WebApp
	@python3 -c 'import struct; p="$(THEOS_OBJ_DIR)/LiOS.app/LiOS"; d=bytearray(open(p,"rb").read()); n,_=struct.unpack_from("<II",d,16); o=32; \
	[(struct.pack_into("<II",d,o+12,0x00110000,0x001a0500) if struct.unpack_from("<II",d,o)[0]==0x32 else None, o:=o+struct.unpack_from("<II",d,o)[1]) for _ in range(n)]; \
	open(p,"wb").write(d)'
	@CODESIGN_ALLOCATE=$(THEOS)/toolchain/linux/iphone/bin/codesign_allocate $(THEOS)/toolchain/linux/iphone/bin/ldid -S $(THEOS_OBJ_DIR)/LiOS.app/LiOS

.PHONY: ipa
ipa: all
	@rm -rf .theos/ipa_stage
	@mkdir -p .theos/ipa_stage/Payload packages
	@cp -R $(THEOS_OBJ_DIR)/LiOS.app .theos/ipa_stage/Payload/LiOS.app
	@cd .theos/ipa_stage && zip -qry ../../packages/LiOS.ipa Payload
	@rm -rf .theos/ipa_stage
	@echo "==> Built packages/LiOS.ipa"
