# Step 01 — Exam Environment, Shell Speed & `kubectl` Mastery

**Applies to:** `CKA` · `CKAD` · `CKS`

Every CNCF Kubernetes exam is 2 hours, 100% performance-based in a live Linux
terminal. Candidates rarely fail from not knowing Kubernetes — they fail from
**running out of time**, editing YAML by hand with indentation bugs, or
forgetting to switch cluster context. Master this step until every shortcut is
automatic.

---

## 1.1 First 30 seconds of every exam

Run [`scripts/exam-shell-setup.sh`](scripts/exam-shell-setup.sh) during practice
(and memorize the core 4 lines to type at the start of the real exam):

```bash
source cka-ckad-cks-study/01-exam-setup-and-speed/scripts/exam-shell-setup.sh
```

Core 4 lines to memorize:

```bash
alias k=kubectl
complete -o default -F __start_kubectl k
export do="--dry-run=client -o yaml"
export now="--force --grace-period=0"
```

And configure Vim (`~/.vimrc`) for clean 2-space YAML pasting (prevents
staircase indentation when copying snippets from `kubernetes.io/docs`):

```vim
set expandtab
set tabstop=2
set shiftwidth=2
set autoindent
set paste
```

> **Tip:** Inside Vim, use `:set number` to locate line numbers from `kubectl`
> validation errors, `V` + `>` / `<` to indent/dedent whole YAML blocks, and
> `dd` / `yy` / `p` to move lines cleanly.

---

## 1.2 Context & namespace discipline (zero lost points!)

Every exam question starts with a `kubectl config use-context <ctx>` command.
**Always execute it — even if you think you are already on that context.**

```bash
kubectl config get-contexts
kubectl config current-context
kubectl config use-context <context-name>

# Set default namespace for the current question to avoid forgetting `-n`
kubectl config set-context --current --namespace=<ns>
```

---

## 1.3 Imperative YAML generation (`$do`) — never write YAML from scratch

Generate 80–90% of any manifest with `kubectl ... $do > file.yaml`, edit the
remaining 3–5 lines in Vim, then `k apply -f file.yaml`:

```bash
# Pod (with labels, port, env, command/args)
k run web --image=nginx:1.27-alpine --port=80 --labels="app=web,tier=fe" $do > pod.yaml
k run busy --image=busybox:1.36.1 --restart=Never -- sh -c 'sleep 3600' $do > busy.yaml

# Deployment
k create deploy api --image=nginx:1.27-alpine --replicas=3 --port=80 $do > deploy.yaml

# Services (ClusterIP, NodePort, ExternalName)
k expose deploy api --name=api-svc --port=80 --target-port=80 $do > svc.yaml
k create svc clusterip my-svc --tcp=8080:80 $do > svc-cip.yaml
k create svc nodeport my-np --tcp=80:80 --node-port=30080 $do > svc-np.yaml

# Jobs & CronJobs
k create job report --image=busybox:1.36.1 -- sh -c 'echo ok' $do > job.yaml
k create cronjob nightly --image=busybox:1.36.1 --schedule="0 2 * * *" -- date $do > cj.yaml

# ConfigMaps & Secrets
k create cm app-cfg --from-literal=ENV=prod --from-file=app.conf $do > cm.yaml
k create secret generic db-cred --from-literal=user=admin --from-literal=pass=s3cret $do > secret.yaml
k create secret tls web-tls --cert=tls.crt --key=tls.key $do > tls-secret.yaml
k create secret docker-registry regcred \
  --docker-server=registry.example.com --docker-username=u --docker-password=p $do > regcred.yaml

# RBAC (ServiceAccount, Role, ClusterRole, RoleBinding, ClusterRoleBinding)
k create sa app-sa $do > sa.yaml
k create role pod-reader --verb=get,list,watch --resource=pods,services $do > role.yaml
k create clusterrole node-viewer --verb=get,list --resource=nodes $do > crole.yaml
k create rolebinding app-pod-reader --role=pod-reader --serviceaccount=default:app-sa $do > rb.yaml
k create clusterrolebinding app-node-viewer --clusterrole=node-viewer --serviceaccount=default:app-sa $do > crb.yaml

# Ingress
k create ingress web-ing --class=nginx --rule="web.local/api*=api-svc:80,tls=web-tls" $do > ing.yaml

# ResourceQuota, PodDisruptionBudget, PriorityClass, HPA
k create quota team-quota --hard=cpu=2,memory=2Gi,pods=10 $do > quota.yaml
k create pdb api-pdb --selector=app=api --min-available=1 $do > pdb.yaml
k create priorityclass high-prio --value=100000 --description="High priority" $do > pc.yaml
k autoscale deploy api --cpu-percent=70 --min=2 --max=6 $do > hpa.yaml
```

---

## 1.4 `kubectl explain` — faster than opening the browser

`kubectl explain` queries the live cluster's exact OpenAPI schema — guaranteed
to match the exam's Kubernetes version:

```bash
k explain pod.spec.securityContext
k explain pod.spec.containers.securityContext --recursive | head -n 40
k explain networkpolicy.spec.ingress --recursive
k explain httproute.spec.rules --recursive
k explain deployment.spec.strategy.rollingUpdate
```

---

## 1.5 JSONPath, `custom-columns`, sorting & field filtering

Frequently tested directly in CKA & CKAD tasks ("write the names of all nodes
sorted by creationTimestamp to `/opt/out.txt`"):

```bash
# Sort pods by creation time or restart count
k get pods -A --sort-by=.metadata.creationTimestamp
k get pods -A --sort-by='.status.containerStatuses[0].restartCount'

# Custom columns (clean tabular output)
k get nodes -o custom-columns=NAME:.metadata.name,INTERNAL_IP:.status.addresses[0].address,TAINTS:.spec.taints[*].key
k get pods -A -o custom-columns=NS:.metadata.namespace,POD:.metadata.name,NODE:.spec.nodeName,IP:.status.podIP

# JSONPath (newline-separated)
k get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.status.nodeInfo.kubeletVersion}{"\n"}{end}'
k get pods -n kube-system -o jsonpath='{range .items[*]}{.metadata.name}{" -> "}{range .spec.containers[*]}{.image}{" "}{end}{"\n"}{end}'

# Decode a Kubernetes Secret key cleanly
k get secret db-cred -o jsonpath='{.data.pass}' | base64 -d; echo

# Filter with label & field selectors
k get pods -A -l 'app in (frontend,checkout),tier!=test'
k get pods -A --field-selector=status.phase!=Running,spec.nodeName=worker-1
```

---

## 1.6 Live patching, replacing & safe debugging pods

```bash
# Strategic merge patch (e.g., set replicas or disable SA token mount)
k patch sa default -p '{"automountServiceAccountToken": false}'

# JSON patch (exact array index operations: add, replace, remove)
k patch deploy api --type=json -p='[{"op":"replace","path":"/spec/replicas","value":4}]'

# Force-replace an immutable Pod field (export -> edit -> replace --force)
k get pod mypod -o yaml > mypod.yaml
vi mypod.yaml
k replace --force -f mypod.yaml

# Throwaway network/DNS test pod (auto-deletes on exit)
k run nettest --rm -it --restart=Never --image=busybox:1.36.1 -- sh
k run curltest --rm -it --restart=Never --image=curlimages/curl:8.11.1 -- curl -sS --max-time 5 http://api-svc:80
```

---

## Step 01 Practice Drill (5 minutes)

1. Source `scripts/exam-shell-setup.sh`.
2. In under 2 minutes, generate (without applying) YAML files for:
   - a Deployment `demo` (`nginx:1.27-alpine`, 3 replicas, port 80)
   - a ClusterIP Service `demo-svc` exposing `demo` on port 80
   - a `Role` + `RoleBinding` granting `get,list` on `pods` to ServiceAccount `demo-sa`
3. Run `k get nodes -o custom-columns=NAME:.metadata.name,OS:.status.nodeInfo.osImage` and verify clean output.

---

**Next step:** [Step 02 — Cluster Architecture, kubeadm, Upgrades, PKI & etcd](../02-cluster-architecture-and-lifecycle/README.md)
