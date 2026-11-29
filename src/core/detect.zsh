######################################################################
#
# rayrc facts — OS type / distribution / package manager
#
######################################################################
__rayrc_determine_os_type() {
    if [[ "$OSTYPE" == "linux-gnu"* || "$OSTYPE" == "linux-musl"* ]]; then
        __rayrc_facts_os_type="linux"
    elif [[ "$OSTYPE" == "darwin"* ]]; then
        __rayrc_facts_os_type="macos"

        ## no package manager on macOS: rayrc does not use brew (its tools come from
        ## GitHub releases / cargo-quickinstall), and detection must not install anything
        ## (it runs on every shell start). __rayrc_require tells how to get what is missing.
        __rayrc_package_manager=""
        __rayrc_pm_update_repo=""
        __rayrc_pm_install=""
    ## TODO: add logic for openWrt, etc..
    else
        echo ""
        __rayrc_log_warn "could not determine OS type..."
        echo ""
        return 8
    fi
}

__rayrc_determin_os_distribution() {
    #
    # would be better to determine if this is an EC2 instance, photon OS, ubuntu, CentOS
    #
    # for EC2:
    #   `sudo dmidecode --string system-uuid'
    #   `cat /sys/hypervisor/uuid'
    #
    if [[ "$__rayrc_facts_os_type" == "macos" ]]; then
        true
    elif [[ "$__rayrc_facts_os_type" == "linux" ]]; then
        if [[ -f "/etc/os-release" ]]; then
            ## __rayrc_pm_update_repo / __rayrc_pm_install: how to call the pm, without sudo
            ## (__rayrc_require in core/installer.zsh decides whether to prefix it).
            ## No pm (Synology) = both empty.
            if grep -q 'ubuntu' "/etc/os-release"; then
                __rayrc_facts_os_distribution="ubuntu"
                __rayrc_package_manager="apt"
                __rayrc_pm_update_repo="apt-get update -y"
                __rayrc_pm_install="env DEBIAN_FRONTEND=noninteractive apt-get install -y"
            elif grep -q 'amazon_linux' "/etc/os-release"; then
                __rayrc_facts_os_distribution="amzn"
                __rayrc_package_manager="yum"
                __rayrc_pm_update_repo="yum makecache"
                __rayrc_pm_install="yum install -y"
            elif grep -q 'rhel' "/etc/os-release"; then
                __rayrc_facts_os_distribution="rhel"
                __rayrc_package_manager="yum"
                __rayrc_pm_update_repo="yum makecache"
                __rayrc_pm_install="yum install -y"
            elif grep -q 'debian' "/etc/os-release"; then
                __rayrc_facts_os_distribution="debian"
                __rayrc_package_manager="apt"
                __rayrc_pm_update_repo="apt-get update -y"
                __rayrc_pm_install="env DEBIAN_FRONTEND=noninteractive apt-get install -y"
            elif grep -q 'centos' "/etc/os-release"; then
                __rayrc_facts_os_distribution="centos"
                __rayrc_package_manager="dnf"
                __rayrc_pm_update_repo="dnf makecache"
                __rayrc_pm_install="dnf install -y"
            elif grep -q 'photon' "/etc/os-release"; then
                __rayrc_facts_os_distribution="photon"
                __rayrc_package_manager="tdnf"
                __rayrc_pm_update_repo="tdnf makecache"
                __rayrc_pm_install="tdnf install -y"
            elif grep -qiE 'arch' "/etc/os-release"; then
                __rayrc_facts_os_distribution="arch"
                __rayrc_package_manager="pacman"
                ## -Sy then -S is a partial upgrade; acceptable for these few base tools
                __rayrc_pm_update_repo="pacman -Sy --noconfirm"
                __rayrc_pm_install="pacman -S --needed --noconfirm"
            elif grep -qiE 'synology' "/etc/os-release"; then
                __rayrc_facts_os_type="linux"
                __rayrc_facts_os_distribution="Synology"
                ## TODO: Synology package manager
                __rayrc_package_manager=""
                __rayrc_pm_update_repo=""
                __rayrc_pm_install=""
            elif grep -qiE 'alpine' "/etc/os-release"; then
                __rayrc_facts_os_type="linux"
                __rayrc_facts_os_distribution="alpine"
                __rayrc_package_manager="apk"
                __rayrc_pm_update_repo="apk update"
                __rayrc_pm_install="apk add"
            elif grep -qiE 'openwrt|lede' "/etc/os-release"; then
                __rayrc_facts_os_type="linux"
                __rayrc_facts_os_distribution="openwrt"
                __rayrc_package_manager="opkg"
                __rayrc_pm_update_repo="opkg update"
                __rayrc_pm_install="opkg install"
            else
                echo ""
                __rayrc_log_warn "could not determine OS distribution.."
                echo ""
                return 8
            fi
        else
            echo ""
            __rayrc_log_warn "could not determine OS distribution.."
            echo ""
        fi
    else
        echo ""
        __rayrc_log_warn "not supported OS type for zsh.."
        echo ""
    fi
}

## the entry unsets these at its end (src/{install,main,uninstall}.zsh)
__rayrc_core_fns+=(__rayrc_determine_os_type __rayrc_determin_os_distribution)
