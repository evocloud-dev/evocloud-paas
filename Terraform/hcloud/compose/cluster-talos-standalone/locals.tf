locals {
  # Patch the generated documents by kind and name.
  talos_controlplane_patches = [
    local.talos_base_patch,
    local.talos_install_patch,
    local.talos_resolver_patch,
    # Only remove the default control-plane taint on this standalone node.
    local.talos_remove_default_node_patch,
    local.talos_standalone_node_patch,
    # Talos propagates user volumes under /var/mnt into the kubelet.
    local.talos_kubelet_patch,
    local.talos_api_server_patch,
    local.talos_controller_manager_patch,
    local.talos_scheduler_patch,
    local.talos_core_dns_patch,
    # Generated KubeNetworkConfig already specifies cluster.local,
    # 10.244.0.0/16 (pods) and 10.96.0.0/12 (services).
    # Cilium handles networking and kube-proxy replacement.
    local.talos_remove_flannel_patch,
    local.talos_remove_kube_proxy_patch,
    local.user_volume_patch,
    local.talos_containerd_config,
  ]
}

# Talos control-plane documents
locals {
  talos_install_patch = yamlencode({
    apiVersion   = "v1alpha1"
    kind         = "UnattendedInstallConfig"
    provisioning = {
      diskSelector = {
        match = "disk.dev_path == \"/dev/sda\""
      }
    }
    installer = {
      image = "ghcr.io/evocloud-dev/oci/installer:${var.talos_version}"
    }
  })

  talos_resolver_patch = yamlencode({
    apiVersion  = "v1alpha1"
    kind        = "ResolverConfig"
    nameservers = [for ip in [var.IDAM_PRIVATE_IP, var.IDAM_REPLICA_PRIVATE_IP, var.HCLOUD_METADATA_NS] : { address = ip }]
    hostDNS = {
      enabled              = true
      forwardKubeDNSToHost = true
      resolveMemberNames   = true
    }

  })

  talos_remove_default_node_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeNodeConfig"
    "$patch"   = "delete"
  })

  talos_standalone_node_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeNodeConfig"
    labels     = { "node-role.kubernetes.io/control-plane" = "", "node.kubernetes.io/exclude-from-external-load-balancers" = "" }
  })

  talos_kubelet_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeletConfig"
    extraArgs  = { "cloud-provider" = "external" }
    config = {
      serverTLSBootstrap    = true
      serializeImagePulls   = false
      maxParallelImagePulls = 5
    }
  })

  talos_api_server_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeAPIServerConfig"
    image      = "ghcr.io/evocloud-dev/oci-fips/kube-apiserver-fips:${var.kubernetes_version}-amd64"
    certExtraSANs = [
      "127.0.0.1",
      "localhost",
      hcloud_server.talos_ctrlplane["node01"].ipv4_address,
      one(hcloud_server.talos_ctrlplane["node01"].network[*].ip)
    ]

  })

  talos_controller_manager_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeControllerManagerConfig"
    image      = "ghcr.io/evocloud-dev/oci-fips/kube-controller-manager-fips:${var.kubernetes_version}-amd64"
    extraArgs = {
      "bind-address"   = "0.0.0.0"
      "cloud-provider" = "external"
    }

  })

  talos_scheduler_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeSchedulerConfig"
    image      = "ghcr.io/evocloud-dev/oci-fips/kube-scheduler-fips:${var.kubernetes_version}-amd64"
    extraArgs = {
      "bind-address" = "0.0.0.0"
    }

  })

  talos_core_dns_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeCoreDNSConfig"
    image      = "ghcr.io/evocloud-dev/oci-fips/coredns-fips:v1.14.7-amd64"

  })

  talos_remove_flannel_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeFlannelCNIConfig"
    "$patch"   = "delete"
  })

  talos_remove_kube_proxy_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeProxyConfig"
    "$patch"   = "delete"
  })
}

# Local storage and containerd
locals {
  user_volume_patch = <<-EOF
    apiVersion: v1alpha1
    kind: UserVolumeConfig
    name: local-storage
    provisioning:
      diskSelector:
        match: disk.dev_path == '/dev/sdb'
      minSize: 150GB
    encryption:
      provider: luks2
      keys:
        - slot: 0
          nodeID: {}
  EOF

  talos_containerd_config = yamlencode({
    machine = {
      files = [
        {
          op      = "create"
          path    = "/etc/cri/conf.d/20-customization.part"
          content = <<-EOT
            [plugins."io.containerd.cri.v1.images"]
              discard_unpacked_layers = false
            [plugins."io.containerd.cri.v1.runtime"]
              device_ownership_from_security_context = true
          EOT
        }
      ]
    }
  })
}

# Machine settings, etcd and Kubernetes bootstrap manifests
locals {
  talos_base_patch = yamlencode({
    machine = {
      sysctls = {
        "fs.inotify.max_user_watches"        = "1048576" # Watchdog
        "fs.inotify.max_user_instances"      = "8192"    # Watchdog
        "net.core.somaxconn"                 = "65535"
        "net.ipv4.neigh.default.gc_thresh1"  = "4096"
        "net.ipv4.neigh.default.gc_thresh2"  = "8192"
        "net.ipv4.neigh.default.gc_thresh3"  = "16384"
        "net.ipv4.tcp_slow_start_after_idle" = "0"
        "user.max_user_namespaces"           = "11255" # User Namespaces
      }
      network = {
        interfaces = [
          {
            interface = "eth0"
            dhcp      = true
            routes = [
              {
                network = "0.0.0.0/0"
                gateway = var.HCLOUD_GATEWAY
                metric  = 1024
              }
            ]
          }
        ]
      }
      certSANs = [
        "127.0.0.1",
        "localhost",
        hcloud_server.talos_ctrlplane["node01"].ipv4_address,
        one(hcloud_server.talos_ctrlplane["node01"].network[*].ip)
      ]
      features = {
        kubernetesTalosAPIAccess = {
          enabled                     = true
          allowedRoles                = ["os:reader", "os:admin"]
          allowedKubernetesNamespaces = ["kube-system", "talos-operator"]
        }
      }
      systemDiskEncryption = {
        ephemeral = {
          provider = "luks2"
          keys = [
            {
              nodeID = {}
              slot   = 0
            }
          ]
        }
        state = {
          provider = "luks2"
          keys = [
            {
              nodeID = {}
              slot   = 0
            }
          ]
        }
      }
      time = {
        servers = [
          "ntp1.hetzner.de",
          "ntp2.hetzner.com"
        ]
      }
    }
    cluster = {
      etcd = {
        image = "ghcr.io/evocloud-dev/oci-fips/etcd-fips:v3.7.2-amd64"
        extraArgs = {
          "listen-metrics-urls" = "http://0.0.0.0:2381"
        }
      }
      //Extra Manifests
      extraManifests = [
        var.TALOS_EXTRA_MANIFESTS["gateway_api_std"],
        var.TALOS_EXTRA_MANIFESTS["gateway_api_exp"],
        var.TALOS_EXTRA_MANIFESTS["kubelet_serving_cert"],
        var.TALOS_EXTRA_MANIFESTS["kube-metric_server"]
      ]
      //Inline Manifests
      inlineManifests = [
        {
          name     = "cilium-and-talos-ccm-deploy"
          contents = <<-EOT
            ---
            apiVersion: rbac.authorization.k8s.io/v1
            kind: ClusterRoleBinding
            metadata:
              name: cilium-install
              annotations:
                ttl.after.delete: "86400s" #Automatically deletes CRB after 24 hours (86400 seconds)
            roleRef:
              apiGroup: rbac.authorization.k8s.io
              kind: ClusterRole
              name: cluster-admin
            subjects:
            - kind: ServiceAccount
              name: cilium-install-sa
              namespace: kube-system
            ---
            apiVersion: v1
            kind: ServiceAccount
            metadata:
              name: cilium-install-sa
              namespace: kube-system
              annotations:
                ttl.after.delete: "86400s" #Automatically deletes SA after 24 hours (86400 seconds)
            ---
            apiVersion: batch/v1
            kind: Job
            metadata:
              name: cilium-deployer
              namespace: kube-system
            spec:
              backoffLimit: 10
              template:
                metadata:
                  labels:
                    job: cilium-deployment
                spec:
                  restartPolicy: OnFailure
                  tolerations:
                    - operator: Exists
                    - effect: NoSchedule
                      operator: Exists
                    - effect: NoExecute
                      operator: Exists
                    - effect: PreferNoSchedule
                      operator: Exists
                    - key: node-role.kubernetes.io/control-plane
                      operator: Exists
                      effect: NoSchedule
                    - key: node-role.kubernetes.io/control-plane
                      operator: Exists
                      effect: NoExecute
                    - key: node-role.kubernetes.io/control-plane
                      operator: Exists
                      effect: PreferNoSchedule
                  affinity:
                    nodeAffinity:
                      requiredDuringSchedulingIgnoredDuringExecution:
                        nodeSelectorTerms:
                          - matchExpressions:
                              - key: node-role.kubernetes.io/control-plane
                                operator: Exists
                  containers:
                  - name: cilium-install
                    image: alpine/helm:4
                    env:
                    - name: KUBERNETES_SERVICE_HOST
                      valueFrom:
                        fieldRef:
                          apiVersion: v1
                          fieldPath: status.podIP
                    - name: KUBERNETES_SERVICE_PORT
                      value: "6443"
                    command:
                      - sh
                      - -c
                      - |
                        helm upgrade --install --namespace kube-system talos-cloud-controller-manager oci://ghcr.io/siderolabs/charts/talos-cloud-controller-manager -f https://raw.githubusercontent.com/evocloud-dev/evocloud-k8s-manifests/refs/heads/main/talos-ccm-gcp.yaml
                        helm repo add cilium https://helm.cilium.io/
                        helm repo update
                        helm upgrade --install cilium cilium/cilium \
                        --version 1.20.5 \
                        --namespace kube-system \
                        --set operator.replicas=1 \
                        --set k8sServiceHost=localhost \
                        --set k8sServicePort=7445 \
                        --set k8sClientRateLimit.qps=50 \
                        --set k8sClientRateLimit.burst=200 \
                        --set cluster.name=${var.cluster_name} \
                        --set cluster.id=1 \
                        --set rollOutCiliumPods=true \
                        --set l2announcements.enabled=true \
                        --set envoyConfig.enabled=true \
                        --set gatewayAPI.enabled=true \
                        --set gatewayAPI.enableAppProtocol=true \
                        --set gatewayAPI.enableAlpn=true \
                        --set devices="{eth0,e+}" \
                        --set-string gatewayAPI.gatewayClass.create=true \
                        --set externalIPs.enabled=true \
                        --set ipam.mode=kubernetes \
                        --set kubeProxyReplacement=true \
                        --set operator.rollOutPods=true \
                        --set cgroup.autoMount.enabled=false \
                        --set cgroup.hostRoot=/sys/fs/cgroup \
                        --set dashboards.enabled=true \
                        --set operator.dashboards.enabled=true \
                        --set operator.prometheus.enabled=true \
                        --set securityContext.capabilities.ciliumAgent="{CHOWN,KILL,NET_ADMIN,NET_RAW,IPC_LOCK,SYS_ADMIN,SYS_RESOURCE,PERFMON,BPF,DAC_OVERRIDE,FOWNER,SETGID,SETUID}" \
                        --set securityContext.capabilities.cleanCiliumState="{NET_ADMIN,SYS_ADMIN,SYS_RESOURCE}"
                  serviceAccount: cilium-install-sa
                  serviceAccountName: cilium-install-sa
                  hostNetwork: true
          EOT
        },
        {
          name     = "evocloud-ns"
          contents = <<-EOT
            apiVersion: v1
            kind: Namespace
            metadata:
              name: evocloud-ns
          EOT
        },
        {
          name     = "flux-helm-deploy"
          contents = <<-EOT
            ---
            #Flux Operator Chart Repo: https://github.com/controlplaneio-fluxcd/charts/tree/main/charts/flux-operator
            apiVersion: rbac.authorization.k8s.io/v1
            kind: ClusterRoleBinding
            metadata:
              name: flux-install
              annotations:
                ttl.after.delete: "86400s" #Automatically deletes CRB after 24 hours (86400 seconds)
            roleRef:
              apiGroup: rbac.authorization.k8s.io
              kind: ClusterRole
              name: cluster-admin
            subjects:
            - kind: ServiceAccount
              name: flux-install
              namespace: kube-system
            ---
            apiVersion: v1
            kind: ServiceAccount
            metadata:
              name: flux-install
              namespace: kube-system
              annotations:
                ttl.after.delete: "86400s" #Automatically deletes SA after 24 hours (86400 seconds)
            ---
            #https://operatorhub.io/operator/flux-operator
            apiVersion: batch/v1
            kind: Job
            metadata:
              name: flux-operator-deploy
              namespace: kube-system
            spec:
              backoffLimit: 10
              template:
                metadata:
                  labels:
                    job: flux-operator-deployment
                spec:
                  containers:
                  - name: helm
                    image: alpine/helm:4
                    command:
                      - sh
                      - -c
                      - |
                        kubectl create namespace flux-system || true
                        helm upgrade --install flux-operator oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator \
                          --namespace flux-system \
                          --create-namespace \
                          --version 0.64.1 \
                          --set web.networkPolicy.create=false \
                          --wait
                  restartPolicy: OnFailure
                  serviceAccount: flux-install
                  serviceAccountName: flux-install
            ---
            #Deploying Flux Instance with Multi-tenancy Disabled
            apiVersion: fluxcd.controlplane.io/v1
            kind: FluxInstance
            metadata:
              name: flux
              namespace: flux-system
              annotations:
                fluxcd.controlplane.io/reconcileEvery: "1h"
                fluxcd.controlplane.io/reconcileArtifactEvery: "15m"
                fluxcd.controlplane.io/reconcileTimeout: "20m"
            spec:
              distribution:
                version: "2.10.x"
                registry: "ghcr.io/fluxcd"
                artifact: "oci://ghcr.io/controlplaneio-fluxcd/flux-operator-manifests"
              components:
                - source-controller
                - kustomize-controller
                - helm-controller
                - notification-controller
                - image-reflector-controller
                - image-automation-controller
                - source-watcher
              cluster:
                type: kubernetes
                multitenant: false
                networkPolicy: false
                domain: "cluster.local"
              kustomize:
                patches:
                  - target:
                      kind: Deployment
                      name: "(kustomize-controller|helm-controller)"
                    patch: |
                      - op: add
                        path: /spec/template/spec/containers/0/args/-
                        value: --concurrent=10
                      - op: add
                        path: /spec/template/spec/containers/0/args/-
                        value: --requeue-dependency=15s
            ---
            ############################################
            # DEPLOYING FLUX-MCP-Server
            ############################################
            apiVersion: fluxcd.controlplane.io/v1
            kind: ResourceSet
            metadata:
              name: flux-operator-mcp
              namespace: flux-system
              annotations:
                fluxcd.controlplane.io/reconcile: "enabled"
                fluxcd.controlplane.io/reconcileEvery: "1h"
                fluxcd.controlplane.io/reconcileTimeout: "20m"
            spec:
              inputs:
                - readonly: true
                  accessFrom: flux-system
              dependsOn:
                - apiVersion: fluxcd.controlplane.io/v1
                  kind: FluxInstance
                  name: flux
                  namespace: flux-system
                  ready: true
              resources:
                - apiVersion: source.toolkit.fluxcd.io/v1
                  kind: OCIRepository
                  metadata:
                    name: flux-mcp-repo
                    namespace: flux-system
                  spec:
                    interval: 12h
                    url: oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator-mcp
                    layerSelector:
                      mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip"
                      operation: copy
                    ref:
                      semver: "0.64.x"
                - apiVersion: helm.toolkit.fluxcd.io/v2
                  kind: HelmRelease
                  metadata:
                    name: flux-mcp-deploy
                    namespace: flux-system
                  spec:
                    serviceAccountName: flux-operator
                    chartRef:
                      kind: OCIRepository
                      name: flux-mcp-repo
                    interval: 30m
                    values:
                      transport: http # defaults to the legacy 'sse' transport
                      readonly: << inputs.readonly >>
                      networkPolicy:
                        ingress:
                          namespaces: [<< inputs.accessFrom >>]
            ---
            ############################################
            #DEPLOYING TOFU FLUX CONTROLLER
            ############################################
            #Tofu-repo helm repository object
            apiVersion: source.toolkit.fluxcd.io/v1
            kind: HelmRepository
            metadata:
              name: tofu-controller-stable
              namespace: flux-system
            spec:
              interval: 24h
              url: https://flux-iac.github.io/tofu-controller
            ---
            #Tofu-deployment logic
            apiVersion: helm.toolkit.fluxcd.io/v2
            kind: HelmRelease
            metadata:
              name: tofu-controller
              namespace: flux-system
            spec:
              chart:
                spec:
                  chart: tofu-controller
                  sourceRef:
                    kind: HelmRepository
                    name: tofu-controller-stable
                  version: "0.17.*"
              interval: 30m
              timeout: 15m0s
              releaseName: tofu-controller
              targetNamespace: flux-system
              install:
                crds: Create
                remediation:
                  retries: 3
              upgrade:
                crds: CreateReplace
                remediation:
                  retries: 3
              driftDetection:
                mode: enabled
              values:
                runner:
                  grpc:
                    maxMessageSize: 30
                replicaCount: 1
                caCertValidityDuration: 24h
                certRotationCheckFrequency: 60m
                resources:
                  requests:
                    cpu: 500m
                    memory: 256Mi
                  limits:
                    memory: 1Gi
            ---
            ############################################
            #DEPLOYING LOCAL PATH STORAGE
            ############################################
            #Reference: https://github.com/rancher/local-path-provisioner/tree/master/deploy/chart/local-path-provisioner
            apiVersion: v1
            kind: Namespace
            metadata:
              name: local-path-storage
              labels:
                pod-security.kubernetes.io/enforce: privileged #Talos default PodSecurity configuration prevents execution of priviledged pods. Adding a label to the namespace will allow ceph to start
            ---
            #Dedicated service account for flux in local-path-storage namespace
            apiVersion: rbac.authorization.k8s.io/v1
            kind: ClusterRoleBinding
            metadata:
              name: flux-local-path-storage
            roleRef:
              apiGroup: rbac.authorization.k8s.io
              kind: ClusterRole
              name: cluster-admin
            subjects:
            - kind: ServiceAccount
              name: flux-local-path-storage-sa
              namespace: local-path-storage
            ---
            apiVersion: v1
            kind: ServiceAccount
            metadata:
              name: flux-local-path-storage-sa
              namespace: local-path-storage
            ---
            apiVersion: source.toolkit.fluxcd.io/v1
            kind: GitRepository
            metadata:
              name: local-path-storage-provisioner
              namespace: local-path-storage
            spec:
              interval: 24h
              url: https://github.com/rancher/local-path-provisioner.git
              ref:
                branch: master
            ---
            apiVersion: helm.toolkit.fluxcd.io/v2
            kind: HelmRelease
            metadata:
              name: local-path-storage-provisioner
              namespace: local-path-storage
            spec:
              chart:
                spec:
                  chart: deploy/chart/local-path-provisioner
                  sourceRef:
                    kind: GitRepository
                    name: local-path-storage-provisioner
                    namespace: local-path-storage
              serviceAccountName: flux-local-path-storage-sa
              interval: 30m0s
              install:
                remediation:
                  retries: 3
              upgrade:
                remediation:
                  retries: 3
              driftDetection:
                mode: enabled
              values:
                storageClass:
                  create: true
                  defaultClass: true
                  defaultVolumeType: hostPath
                  name: local-path-storage
                  reclaimPolicy: Delete
                nodePathMap:
                  - node: DEFAULT_PATH_FOR_NON_LISTED_NODES
                    paths:
                      - /var/mnt/local-storage
            ---
            ############################################
            #HEADLAMP DEPLOYMENT
            ############################################
            #Dedicated service account for headlamp
            apiVersion: rbac.authorization.k8s.io/v1
            kind: ClusterRoleBinding
            metadata:
              name: flux-headlamp
            roleRef:
              apiGroup: rbac.authorization.k8s.io
              kind: ClusterRole
              name: cluster-admin
            subjects:
            - kind: ServiceAccount
              name: flux-headlamp-sa
              namespace: kube-system
            ---
            apiVersion: v1
            kind: ServiceAccount
            metadata:
              name: flux-headlamp-sa
              namespace: kube-system
            ---
            apiVersion: source.toolkit.fluxcd.io/v1
            kind: HelmRepository
            metadata:
              name: headlamp-release
              namespace: kube-system
            spec:
              interval: 24h
              url: https://kubernetes-sigs.github.io/headlamp
            ---
            apiVersion: helm.toolkit.fluxcd.io/v2
            kind: HelmRelease
            metadata:
              name: headlamp
              namespace: kube-system
            spec:
              chart:
                spec:
                  chart: headlamp
                  sourceRef:
                    kind: HelmRepository
                    name: headlamp-release
                  version: "0.47.*"
              serviceAccountName: flux-headlamp-sa
              interval: 30m0s
              timeout: 25m0s
              driftDetection:
                mode: enabled
              values:
                serviceAccount:
                  name: "headlamp-admin"
                ingress:
                  enabled: false
                config:
                  pluginsDir: /build/plugins
                initContainers:
                  - command:
                      - /bin/sh
                      - -c
                      - mkdir -p /build/plugins && cp -r /plugins/* /build/plugins/
                    image: ghcr.io/evocloud-dev/oci/evoheadlamp-plugins:0.2.5 #custom-built plugin image
                    imagePullPolicy: Always
                    name: headlamp-plugins
                    securityContext:
                      runAsNonRoot: false
                      privileged: false
                      runAsUser: 0
                      runAsGroup: 101
                    volumeMounts:
                      - mountPath: /build/plugins
                        name: headlamp-plugins
                persistentVolumeClaim:
                  enabled: true
                  accessModes:
                    - ReadWriteOnce
                  size: 1Gi
                volumeMounts:
                  - mountPath: /build/plugins
                    name: headlamp-plugins
                volumes:
                  - name: headlamp-plugins
                    persistentVolumeClaim:
                      claimName: headlamp
            ---
          EOT
        },
      ]
    }
  })
}
