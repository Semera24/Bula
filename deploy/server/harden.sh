#!/usr/bin/env bash
# One-time hardening of the shared production VPS (Ubuntu 24.04 LTS),
# before either app is installed (D-38). Run as root, ONCE, from the
# provider's console or the first SSH session:
#
#   ADMIN_USER=guangut bash harden.sh
#
# What it does:
#   1. an admin user with sudo, who logs in with the SSH key(s) already in
#      root's authorized_keys (or ADMIN_KEY=<public key line>);
#   2. SSH: keys only, no root login, no passwords, 3 tries;
#   3. firewall (ufw): only 22, 80, 443 in;
#   4. automatic security updates (unattended-upgrades), reboot at 03:30
#      Addis time (00:30 UTC) only when an update needs one;
#   5. fail2ban for SSH;
#   6. Docker and Compose from Ubuntu's own packages; the admin user may
#      run them;
#   7. journald capped at 500 MB, time in UTC with NTP, 2 GB swap;
#   8. /opt/bula and /opt/weraje owned by the admin user, mode 750.
#
# Safety: SSH settings change only after the admin user's key is in place,
# and only after `sshd -t` accepts them. Keep the provider's console open
# until a NEW terminal can log in as the admin user.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root." >&2; exit 1; }
admin="${ADMIN_USER:?set ADMIN_USER, e.g. ADMIN_USER=guangut}"
[[ "$admin" =~ ^[a-z][a-z0-9_-]{1,30}$ ]] || { echo "Bad user name." >&2; exit 1; }
. /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 ]] ||
  echo "Warning: written for Ubuntu 24.04, this is $PRETTY_NAME." >&2

step() { echo; echo "== $*"; }

step "1. Admin user $admin"
if ! id "$admin" >/dev/null 2>&1; then
  adduser --disabled-password --gecos "" "$admin"
fi
usermod -aG sudo "$admin"
install -d -m 700 -o "$admin" -g "$admin" "/home/$admin/.ssh"
keys="/home/$admin/.ssh/authorized_keys"
if [[ -n "${ADMIN_KEY:-}" ]]; then
  echo "$ADMIN_KEY" >> "$keys"
elif [[ -s /root/.ssh/authorized_keys ]]; then
  cat /root/.ssh/authorized_keys >> "$keys"
fi
sort -u -o "$keys" "$keys" 2>/dev/null || true
chown "$admin:$admin" "$keys" 2>/dev/null || true
chmod 600 "$keys" 2>/dev/null || true
if ! grep -qE '^(ssh-(ed25519|rsa)|ecdsa-sha2-nistp256) ' "$keys" 2>/dev/null; then
  echo "No SSH public key for $admin. Give ADMIN_KEY='ssh-ed25519 AAAA... you@mac'." >&2
  echo "SSH is left unchanged so you are not locked out." >&2
  exit 1
fi
echo "$admin may log in with $(grep -c . "$keys") key(s)."
if ! sudo -l -U "$admin" | grep -q NOPASSWD; then
  echo "Set a sudo password for $admin now (used for sudo only, not for SSH):"
  passwd "$admin"
fi

step "2. SSH: keys only"
cat > /etc/ssh/sshd_config.d/10-hardening.conf <<EOF
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
MaxAuthTries 3
LoginGraceTime 30
X11Forwarding no
AllowUsers $admin
EOF
sshd -t
systemctl reload ssh

step "3. Firewall"
apt-get update -q
DEBIAN_FRONTEND=noninteractive apt-get install -yq ufw fail2ban unattended-upgrades \
  docker.io docker-compose-v2 ca-certificates curl gnupg
ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
ufw status verbose

step "4. Automatic security updates"
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF
cat > /etc/apt/apt.conf.d/52bula-unattended <<'EOF'
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "00:30";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
EOF
systemctl enable --now unattended-upgrades

step "5. fail2ban for SSH"
cat > /etc/fail2ban/jail.d/sshd.local <<'EOF'
[sshd]
enabled = true
maxretry = 5
findtime = 10m
bantime = 1h
EOF
systemctl enable --now fail2ban
systemctl restart fail2ban

step "6. Docker"
systemctl enable --now docker
usermod -aG docker "$admin"
# Docker writes its own firewall rules for published ports, past ufw. Only
# Caddy publishes 80 and 443; nothing else may publish a port (compose
# files here publish none). Logs capped per container:
mkdir -p /etc/docker
cat > /etc/docker/daemon.json <<'EOF'
{ "log-driver": "json-file", "log-opts": { "max-size": "20m", "max-file": "5" },
  "live-restore": true }
EOF
systemctl restart docker
docker network inspect web >/dev/null 2>&1 || docker network create web

step "7. Logs, time, swap"
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=500M\n' > /etc/systemd/journald.conf.d/size.conf
systemctl restart systemd-journald
timedatectl set-timezone UTC
timedatectl set-ntp true
if ! swapon --show | grep -q /swapfile; then
  fallocate -l 2G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile
  grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  sysctl -w vm.swappiness=10 >/dev/null
  echo 'vm.swappiness=10' > /etc/sysctl.d/90-swap.conf
fi

step "8. App folders"
for d in /opt/bula /opt/bula/incoming /opt/weraje /srv/files; do
  install -d -m 750 -o "$admin" -g "$admin" "$d"
done
# Bula's encrypted backups: written by the backup container's postgres user
# (uid 999), readable by the admin group for the daily pull.
install -d -m 2750 -o 999 -g "$admin" /opt/bula/backups

step "Done"
echo "Before closing this session: open a NEW terminal and check"
echo "  ssh $admin@<server>   (works, with your key)"
echo "  ssh root@<server>     (refused)"
echo "Then log out and back in as $admin once, so the docker group applies."
