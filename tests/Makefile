VM_VERSION ?= 24.04.5
VM_MAJOR_MINOR := $(shell printf '%s' "$(VM_VERSION)" | cut -d. -f1,2)
VM_NAME ?= test-workstation-kubuntu-$(VM_MAJOR_MINOR)
VM_FOLDER ?= $(HOME)/VirtualBox VMs
VM_OUTPUT ?= $(CURDIR)/vm/$(VM_NAME)
VM_DISK ?= $(VM_FOLDER)/$(VM_NAME)/$(VM_NAME).root
VM_USER_DATA_ISO ?= $(CURDIR)/user_data-$(VM_MAJOR_MINOR).iso
VM_ISO ?= $(HOME)/Downloads/ubuntu-$(VM_VERSION)-live-server-amd64.iso

VM_HOSTONLY_IF ?= vboxnet0
VM_HOSTONLY_IP ?= 192.168.56.1
VM_HOSTONLY_DHCP_IP ?= 192.168.56.2
VM_HOSTONLY_MASK ?= 255.255.255.0
VM_HOSTONLY_DHCP_LOWER ?= 192.168.56.100
VM_HOSTONLY_DHCP_UPPER ?= 192.168.56.200


.PHONY: setup-vboxnet
setup-vboxnet:
	@if ! VBoxManage list hostonlyifs | grep -q "^Name:[[:space:]]*$(VM_HOSTONLY_IF)$$"; then \
		VBoxManage hostonlyif create; \
	fi
	VBoxManage hostonlyif ipconfig "$(VM_HOSTONLY_IF)" \
		--ip "$(VM_HOSTONLY_IP)" \
		--netmask "$(VM_HOSTONLY_MASK)"
	VBoxManage dhcpserver modify --interface "$(VM_HOSTONLY_IF)" \
		--server-ip "$(VM_HOSTONLY_DHCP_IP)" \
		--netmask "$(VM_HOSTONLY_MASK)" \
		--lower-ip "$(VM_HOSTONLY_DHCP_LOWER)" \
		--upper-ip "$(VM_HOSTONLY_DHCP_UPPER)" \
		--set-opt=3 "$(VM_HOSTONLY_IP)" \
		--set-opt=6 "$(VM_HOSTONLY_IP)" \
		--enable \
	|| VBoxManage dhcpserver add --interface "$(VM_HOSTONLY_IF)" \
		--server-ip "$(VM_HOSTONLY_DHCP_IP)" \
		--netmask "$(VM_HOSTONLY_MASK)" \
		--lower-ip "$(VM_HOSTONLY_DHCP_LOWER)" \
		--upper-ip "$(VM_HOSTONLY_DHCP_UPPER)" \
		--set-opt=3 "$(VM_HOSTONLY_IP)" \
		--set-opt=6 "$(VM_HOSTONLY_IP)" \
		--enable


.PHONY: start-full-install start-test # ~41min to run
start-test: start-full-install
start-full-install:
	@if [ ! -f "$(VM_FOLDER)/$(VM_NAME)/$(VM_NAME).vbox" ]; then \
		echo "ERROR: VM not found at '$(VM_FOLDER)/$(VM_NAME)/$(VM_NAME).vbox'; run 'make build-vm' first." >&2; \
		exit 1; \
	fi
	VBoxManage controlvm "$(VM_NAME)" poweroff || true
	rm -rf "$(VM_OUTPUT)"
	mkdir -p "$(VM_OUTPUT)"
	VBoxManage snapshot "$(VM_NAME)" restore post-build

	VBoxManage startvm "$(VM_NAME)"


.PHONY: build-vm # ~16m to run
build-vm: setup-vboxnet
	@if [ -f "$(VM_FOLDER)/$(VM_NAME)/$(VM_NAME).vbox" ]; then \
		echo "VM '$(VM_NAME)' already exists at '$(VM_FOLDER)/$(VM_NAME)/$(VM_NAME).vbox'." >&2; \
		exit 0; \
	fi
	@if [ -z "$(VM_ISO)" ] || [ ! -f "$(VM_ISO)" ]; then \
		echo "ERROR: ISO not found at '$(VM_ISO)' (set VM_VERSION=XX.YY.Z or VM_ISO=/path/to.iso)" >&2; \
		exit 1; \
	fi
	mkdir -p "$(VM_OUTPUT)"
	VBoxManage createvm --register \
		--name "$(VM_NAME)" \
		--basefolder "$(VM_FOLDER)"

	# Configure VM hardware (host-only NIC routes via host nftables firewall)
	VBoxManage modifyvm "$(VM_NAME)" \
		--description https://github.com/ZeePal/workstation-kubuntu \
		--ostype Ubuntu_64 \
		--memory 4096 --nestedpaging on \
		--cpus 4 --cpu-profile host --pae on --longmode on \
		--acpi on --ioapic on --x2apic on --firmware efi --rtcuseutc on \
		--boot1 dvd --boot2 disk --boot3 none --boot4 none \
		--nic1 hostonly --nictype1 virtio \
		--host-only-adapter1 "$(VM_HOSTONLY_IF)" \
		--graphicscontroller vmsvga --vram 128 --accelerate3d on --monitorcount 1 \
		--audio pulse --audiocodec ad1980 --audioin off --audioout on \
		--mouse usbtablet --usbohci on \
		--clipboard-mode disabled --draganddrop disabled

	# Add new root disk to VM
	VBoxManage storagectl "$(VM_NAME)" \
		--name "SATA Controller" \
		--add sata --portcount 3 \
		--hostiocache on --bootable on
	VBoxManage createmedium disk --size 51200 \
		--filename "$(VM_DISK)"
	VBoxManage storageattach "$(VM_NAME)" --storagectl "SATA Controller" \
		--type hdd --port 0 --device 0 --nonrotational on \
		--medium "$(VM_DISK)"

	# Attach installation ISO
	VBoxManage storageattach "$(VM_NAME)" --storagectl "SATA Controller" \
		--type dvddrive --port 1 --device 0 \
		--medium "$(VM_ISO)"

	# Generate user_data ISO & Attach
	cloud-localds "$(VM_USER_DATA_ISO)" user_data.yaml
	VBoxManage storageattach "$(VM_NAME)" --storagectl "SATA Controller" \
		--type dvddrive --port 2 --device 0 \
		--medium "$(VM_USER_DATA_ISO)"

	# Configure Shared Folders between VM & Host
	VBoxManage sharedfolder add "$(VM_NAME)" \
		--name workstation-kubuntu \
		--hostpath "$(CURDIR)/.." \
		--auto-mount-point /mnt/workstation-kubuntu \
		--automount --readonly
	VBoxManage sharedfolder add "$(VM_NAME)" \
		--name dotfiles \
		--hostpath "$(HOME)/.dotfiles" \
		--auto-mount-point /mnt/dotfiles \
		--automount --readonly
	VBoxManage sharedfolder add "$(VM_NAME)" \
		--name output \
		--hostpath "$(VM_OUTPUT)" \
		--auto-mount-point /mnt/output \
		--automount

	# Start autoinstall & First boot for user_data
	VBoxManage startvm "$(VM_NAME)"
	while true; do \
		if VBoxManage list runningvms | grep -q "\"$(VM_NAME)\""; then \
			echo 'Waiting for autoinstall & user_data to finish...'; \
			sleep 10; \
		else \
			break; \
		fi \
	done

	# Detach Install & user_data ISOs
	VBoxManage storageattach "$(VM_NAME)" --storagectl "SATA Controller" \
		--type dvddrive --port 1 --device 0 \
		--medium none
	VBoxManage storageattach "$(VM_NAME)" --storagectl "SATA Controller" \
		--type dvddrive --port 2 --device 0 \
		--medium none

	# Snapshot ready for testing VM
	VBoxManage snapshot "$(VM_NAME)" take post-build


.PHONY: clean
clean:
	VBoxManage unregistervm --delete "$(VM_NAME)" || true
	VBoxManage closemedium --delete disk "$(VM_DISK)" || true
	rm -rf "$(VM_FOLDER)/$(VM_NAME)" "$(VM_OUTPUT)" "$(VM_USER_DATA_ISO)"
