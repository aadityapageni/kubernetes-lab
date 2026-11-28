#!/usr/bin/env bash
# CKA / CKAD / CKS exam-day shell & vim speed setup.
# Source this file at the start of any study session or type the key lines in the first 30 seconds of the exam:
#   source cka-ckad-cks-study/01-exam-setup-and-speed/scripts/exam-shell-setup.sh

if command -v kubectl >/dev/null 2>&1; then
  # shellcheck disable=SC1090
  source <(kubectl completion bash) 2>/dev/null || true
fi

alias k=kubectl
complete -o default -F __start_kubectl k 2>/dev/null || true

export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"

alias kgp='kubectl get pods -o wide'
alias kga='kubectl get all -o wide'
alias kgn='kubectl get nodes -o wide'
alias kdp='kubectl describe pod'
alias kns='kubectl config set-context --current --namespace'
alias kaf='kubectl apply -f'
alias kdf='kubectl delete -f'

cat <<'EOF' > "${HOME}/.vimrc"
set expandtab
set tabstop=2
set shiftwidth=2
set autoindent
set paste
EOF

echo "Exam shell environment configured:"
echo "  k   = kubectl (with completion)"
echo "  \$do = $do"
echo "  \$now = $now"
echo "  ~/.vimrc configured for 2-space YAML editing"
