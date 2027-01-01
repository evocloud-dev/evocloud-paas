#--------------------------------------------------
# EvoCloud Admin Cluster
#--------------------------------------------------

# Locals for better variable manipulation
locals {
  trusted_roots_patch = <<-EOF
    apiVersion: v1alpha1
    kind: TrustedRootsConfig
    name: evoidp-ca-certificate
    certificates: |-
      ${replace(data.local_file.evoidp_ca.content, "\n", "\n  ")}
  EOF

  # Dragonfly P2P: send pulls from every registry through the local
  # dragonfly-client (DaemonSet, hostNetwork). If the client isn't running,
  # containerd falls back to the real registry.
  dragonfly_p2p =   <<-EOT
    apiVersion   = "v1alpha1"
    kind         = "RegistryMirrorConfig"
    name         = "*"
    endpoints    = [{ url = "http://127.0.0.1:4001" }]
    skipFallback = false
  EOT
}

data "azurerm_image" "evok8s-image" {
  name                = var.TALOS_AMI_NAME
  resource_group_name = var.AZ_STORAGE_RG
}

# IPA CA Certificate Lookup
data "local_file" "evoidp_ca" {
  filename = "/etc/ipa/ca.crt"
}

#------------------------------------------------------
# AZURE LOAD BALANCER
#------------------------------------------------------
resource "azurerm_public_ip" "lb_pip" {
  name                = "${var.TALOS_LB_NAME}-pip"
  location            = var.rg_location
  resource_group_name = var.rg_name
  allocation_method   = "Static"
  #sku                 = "Standard"
}

resource "azurerm_lb" "this" {
  name                = var.TALOS_LB_NAME
  location            = var.rg_location
  resource_group_name = var.rg_name
  #sku                 = "Standard"

  frontend_ip_configuration {
    name                 = "PublicIPAddress"
    public_ip_address_id = azurerm_public_ip.lb_pip.id
  }
}

resource "azurerm_lb_backend_address_pool" "controlplane_pool" {
  name            = "controlplane-backend-pool"
  loadbalancer_id = azurerm_lb.this.id
}

resource "azurerm_lb_outbound_rule" "OutboundTraffic" {
  name                    = "OutboundRule"
  loadbalancer_id         = azurerm_lb.this.id
  protocol                = "All"
  backend_address_pool_id = azurerm_lb_backend_address_pool.controlplane_pool.id

  frontend_ip_configuration {
    name = "PublicIPAddress"
  }
}
# --- Health Probes ---

resource "azurerm_lb_probe" "k8s_apiserver" {
  name                = "probe-k8s-apiserver"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = "Tcp"
  port                = 6443
  interval_in_seconds = 15
  number_of_probes    = 2
}

resource "azurerm_lb_probe" "talos_apid" {
  name                = "probe-talos-apid"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = "Tcp"
  port                = 50000
  interval_in_seconds = 15
  number_of_probes    = 2
}

resource "azurerm_lb_probe" "http" {
  name                = "probe-http"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = "Tcp"
  port                = 80
  interval_in_seconds = 15
  number_of_probes    = 2
}

resource "azurerm_lb_probe" "https" {
  name                = "probe-https"
  loadbalancer_id     = azurerm_lb.this.id
  protocol            = "Tcp"
  port                = 443
  interval_in_seconds = 15
  number_of_probes    = 2
}

# --- LB Rules  ---

resource "azurerm_lb_rule" "apiserver" {
  name                           = "rule-k8s-apiserver"
  loadbalancer_id                = azurerm_lb.this.id
  protocol                       = "Tcp"
  frontend_port                  = 6443
  backend_port                   = 6443
  frontend_ip_configuration_name = "PublicIPAddress"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.controlplane_pool.id]
  probe_id                       = azurerm_lb_probe.k8s_apiserver.id
  disable_outbound_snat          = true
}

resource "azurerm_lb_rule" "apid" {
  name                           = "rule-talos-apid"
  loadbalancer_id                = azurerm_lb.this.id
  protocol                       = "Tcp"
  frontend_port                  = 50000
  backend_port                   = 50000
  frontend_ip_configuration_name = "PublicIPAddress"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.controlplane_pool.id]
  probe_id                       = azurerm_lb_probe.talos_apid.id
  disable_outbound_snat          = true
}

resource "azurerm_lb_rule" "httproute" {
  name                           = "rule-http"
  loadbalancer_id                = azurerm_lb.this.id
  protocol                       = "Tcp"
  frontend_port                  = 80
  backend_port                   = 80
  frontend_ip_configuration_name = "PublicIPAddress"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.controlplane_pool.id]
  probe_id                       = azurerm_lb_probe.http.id
  disable_outbound_snat          = true
}

resource "azurerm_lb_rule" "httpsroute" {
  name                           = "rule-https"
  loadbalancer_id                = azurerm_lb.this.id
  protocol                       = "Tcp"
  frontend_port                  = 443
  backend_port                   = 443
  frontend_ip_configuration_name = "PublicIPAddress"
  backend_address_pool_ids       = [azurerm_lb_backend_address_pool.controlplane_pool.id]
  probe_id                       = azurerm_lb_probe.https.id
  disable_outbound_snat          = true
}

#------------------------------------------------------
# Control Planes
#------------------------------------------------------
resource "azurerm_network_interface" "controlplane" {
  for_each = var.TALOS_CTRL_NODES

  name                = "${each.value}-nic"
  location            = var.rg_location
  resource_group_name = var.rg_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.admin_subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_network_interface_security_group_association" "controlplane" {
  for_each = var.TALOS_CTRL_NODES

  network_interface_id      = azurerm_network_interface.controlplane[each.key].id
  network_security_group_id = var.cntrl_plane_sgr
}

resource "azurerm_network_interface_backend_address_pool_association" "controlplane" {
  for_each = var.TALOS_CTRL_NODES

  network_interface_id    = azurerm_network_interface.controlplane[each.key].id
  ip_configuration_name   = "internal"
  backend_address_pool_id = azurerm_lb_backend_address_pool.controlplane_pool.id
}

resource "azurerm_linux_virtual_machine" "controlplane" {
  for_each = var.TALOS_CTRL_NODES

  name                  = each.value
  location              = var.rg_location
  resource_group_name   = var.rg_name
  size                  = var.TALOS_CTRL_INSTANCE_SIZE
  network_interface_ids = [azurerm_network_interface.controlplane[each.key].id]

  admin_username                  = var.CLOUD_USER
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.CLOUD_USER
    public_key = "${file("${var.PUBLIC_KEY_PAIR}")}"
  }

  source_image_id = data.azurerm_image.evok8s-image.id # Custom Talos image resource ID

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 128
  }
}

#------------------------------------------------------
# Worker Nodes
#------------------------------------------------------
resource "azurerm_network_interface" "worker" {
  for_each = var.TALOS_WKLD_NODES

  name                = "${each.value.short_name}-nic"
  location            = var.rg_location
  resource_group_name = var.rg_name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.admin_subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_network_interface_security_group_association" "worker" {
  for_each = var.TALOS_WKLD_NODES

  network_interface_id      = azurerm_network_interface.worker[each.key].id
  network_security_group_id = var.worker_sgr
}

resource "azurerm_linux_virtual_machine" "worker" {
  for_each = var.TALOS_WKLD_NODES

  name                  = each.value.short_name
  location              = var.rg_location
  resource_group_name   = var.rg_name
  size                  = var.TALOS_WKLD_INSTANCE_SIZE
  network_interface_ids = [azurerm_network_interface.worker[each.key].id]

  admin_username                  = var.CLOUD_USER
  disable_password_authentication = true

  admin_ssh_key {
    username   = var.CLOUD_USER
    public_key = "${file("${var.PUBLIC_KEY_PAIR}")}"
  }

  source_image_id = data.azurerm_image.evok8s-image.id

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 128
  }
}

resource "azurerm_managed_disk" "extra_disk" {
  for_each = { for k, v in var.TALOS_WKLD_NODES : k => v if v.extra_volume }

  name                 = "${each.value.short_name}-extra-disk"
  location             = var.rg_location
  resource_group_name  = var.rg_name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.BASE_VOLUME_200

  tags = {
    managed-by   = "EvoCloud"
    attached-to  = each.value.short_name
  }
}

resource "azurerm_virtual_machine_data_disk_attachment" "disk_attachment" {
  for_each = { for k, v in var.TALOS_WKLD_NODES : k => v if v.extra_volume }

  managed_disk_id    = azurerm_managed_disk.extra_disk[each.key].id
  virtual_machine_id = azurerm_linux_virtual_machine.worker[each.key].id
  lun                = index(keys(var.TALOS_WKLD_NODES), each.key)
  caching            = "ReadWrite"
}

#--------------------------------------------------
# Configuring Talos Kubernetes Cluster
#--------------------------------------------------
resource "talos_machine_secrets" "talos_vm" {}

data "talos_client_configuration" "talosconfig" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  
  endpoints = [azurerm_public_ip.lb_pip.ip_address]
}

#-----------------------------------------------------
## Generate Talos Controlplane Machine Configuration
#-----------------------------------------------------
data "talos_machine_configuration" "talos_controlplane" {
  depends_on = [azurerm_linux_virtual_machine.controlplane]

  cluster_name       = var.cluster_name
  cluster_endpoint   = "https://${azurerm_public_ip.lb_pip.ip_address}:6443"
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.talos_vm.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  docs               = false
  examples           = false

  config_patches = [
    yamlencode({
      machine = {
        sysctls = {
          "fs.inotify.max_user_watches" = "1048576"
          "fs.inotify.max_user_instances" = "8192"
          "net.ipv4.neigh.default.gc_thresh1" = "4096"
          "net.ipv4.neigh.default.gc_thresh2" = "8192"
          "net.ipv4.neigh.default.gc_thresh3" = "16384"
          "net.ipv4.tcp_slow_start_after_idle" = "0"
          "user.max_user_namespaces" = "11255"
        }
        network = {
          nameservers = [var.idam_server_ip, var.idam_replica_ip]
          interfaces = [
            {
              interface = "eth0"
              dhcp      = true
              routes     = [
                {
                  network = "0.0.0.0/0"
                  gateway = cidrhost(var.ADMIN_SUBNET_CIDR, 1)
                  metric  = 1024
                }
              ]
            }
          ]
        }
        certSANs = concat(
          ["127.0.0.1", "localhost"],
          [azurerm_public_ip.lb_pip.ip_address]
        )
        kubelet = {
          extraArgs = {
            cloud-provider = "external"
            rotate-server-certificates = true
          }
          extraConfig = {
            serializeImagePulls = false
            maxParallelImagePulls = 5
            #featureGates = {
            #  UserNamespacesSupport = true
            #  UserNamespacesPodSecurityStandards = true
            #}
          }
        }
        features = {
          kubernetesTalosAPIAccess = {
            enabled = true
            allowedRoles = ["os:reader"]
            allowedKubernetesNamespaces = ["kube-system"]
          }
        }
        systemDiskEncryption = {
          ephemeral = {
            provider = "luks2"
            keys = [
              {
                nodeID = {}
                slot = 0
              }
            ]
          }
          state = {
            provider = "luks2"
            keys = [
              {
                nodeID = {}
                slot = 0
              }
            ]
          }
        }
      }
      cluster = {
        controllerManager = {
          resources = {
            requests = {
              cpu = "200m"
              memory = "256Mi"
            }
            limits = {
              cpu = "1"
              memory = "512Mi"
            }
          }
        }
        scheduler = {
          resources = {
            requests = {
              cpu = "200m"
              memory = "256Mi"
            }
            limits = {
              cpu = "1"
              memory = "512Mi"
            }
          }
        }
        apiServer = {
          resources = {
            requests = {
              cpu = "500m"
              memory = "1Gi"
            }
            limits = {
              cpu = "2"
              memory = "2Gi"
            }
          }
          #extraArgs = {
          #  feature-gates = "UserNamespacesSupport=true,UserNamespacesPodSecurityStandards=true"
          #}
          certSANs = concat(
            ["127.0.0.1", "localhost"],
            [azurerm_public_ip.lb_pip.ip_address]
          )
        }
        network = {
          cni = {
            name = "none"
          }
          dnsDomain = "cluster.local"
          podSubnets = ["10.17.0.0/17"]
          serviceSubnets = ["10.17.128.0/17"]
        }
        proxy = {
          disabled = true
        }
        #A bug with Talos prevents discovery mechanism to work properly: https://github.com/siderolabs/talos/issues/9980
        #https://www.talos.dev/v1.9/talos-guides/discovery/
        discovery = {
          enabled = true
          registries = {
            kubernetes = {
              disabled = false
            }
            service = {
              disabled = true
            }
          }
        }
        extraManifests = [
          var.TALOS_EXTRA_MANIFESTS["gateway_api_std"],
          var.TALOS_EXTRA_MANIFESTS["gateway_api_exp"],
          var.TALOS_EXTRA_MANIFESTS["kubelet_serving_cert"],
          var.TALOS_EXTRA_MANIFESTS["kube-metric_server"]
        ]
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
                      image: alpine/helm:3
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
                          --version 1.19.2 \
                          --namespace kube-system \
                          --set operator.replicas=2 \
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
                          --set securityContext.capabilities.ciliumAgent="{CHOWN,KILL,NET_ADMIN,NET_RAW,IPC_LOCK,SYS_ADMIN,SYS_RESOURCE,DAC_OVERRIDE,FOWNER,SETGID,SETUID}" \
                          --set securityContext.capabilities.cleanCiliumState="{NET_ADMIN,SYS_ADMIN,SYS_RESOURCE}"
                      resources:
                        requests:
                          cpu: 200m
                          memory: 256Mi
                        limits:
                          cpu: 1
                          memory: 1Gi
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
              #https://github.com/controlplaneio-fluxcd/charts/tree/main/charts/flux-operator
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
                      image: alpine/helm:3
                      command:
                        - sh
                        - -c
                        - |
                          kubectl create namespace flux-system || true
                          helm upgrade --install flux-operator oci://ghcr.io/controlplaneio-fluxcd/charts/flux-operator \
                            --namespace flux-system \
                            --create-namespace \
                            --version 0.45.1 \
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
                  version: "2.8.x"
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
            EOT
          },
        ]
      }
    }),
    local.talos_containerd_config,
    local.trusted_roots_patch,
    local.apiserver_oidc_patch,
  ]
}

resource "time_sleep" "timer" {
  depends_on      = [azurerm_network_interface_backend_address_pool_association.controlplane, data.talos_machine_configuration.talos_controlplane]
  create_duration = "20s"
}

resource "talos_machine_configuration_apply" "controlplane" {
  depends_on = [time_sleep.timer]

  for_each                    = azurerm_linux_virtual_machine.controlplane
  client_configuration        = talos_machine_secrets.talos_vm.client_configuration
  machine_configuration_input = data.talos_machine_configuration.talos_controlplane.machine_configuration
  endpoint                    = each.value.private_ip_address
  node                        = each.value.private_ip_address
}

#-----------------------------------------------------
## Generate Talos Worker Machine Configuration
#-----------------------------------------------------
data "talos_machine_configuration" "talos_worker" {
  cluster_name       = var.cluster_name
  cluster_endpoint   = "https://${azurerm_public_ip.lb_pip.ip_address}:6443"
  machine_type       = "worker"
  machine_secrets    = talos_machine_secrets.talos_vm.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version

  config_patches = [
    yamlencode({
      machine = {
        network = {
          nameservers = [var.idam_server_ip, var.idam_replica_ip]
          interfaces = [
            {
              interface = "eth0"
              dhcp      = true
              routes     = [
                {
                  network = "0.0.0.0/0"
                  gateway = cidrhost(var.ADMIN_SUBNET_CIDR, 1)
                }
              ]
            }
          ]
        }
        kubelet = {
          extraArgs = {
            cloud-provider = "external"
            rotate-server-certificates = true
          }
        }
        install = {
          extraKernelArgs = ["talos.dashboard.disabled=1"]
        }
        systemDiskEncryption = {
          ephemeral = {
            provider = "luks2"
            options = ["no_read_workqueue", "no_write_workqueue"]
            keys = [
              {
                nodeID = {}
                slot = 0
              }
            ]
          }
          state = {
            provider = "luks2"
            options = ["no_read_workqueue", "no_write_workqueue"]
            keys = [
              {
                nodeID = {}
                slot = 0
              }
            ]
          }
        }
      }
      cluster = {
        network = {
          cni = {
            name = "none"
          }
          dnsDomain = "cluster.local"
          podSubnets = ["10.17.0.0/17"]
          serviceSubnets = ["10.17.128.0/17"]
        }
      }
    }),
    local.talos_containerd_config,
    local.trusted_roots_patch,
    local.dragonfly_p2p,
  ]
}

resource "talos_machine_configuration_apply" "worker" {
  depends_on = [
    data.talos_machine_configuration.talos_worker,
    azurerm_network_interface_backend_address_pool_association.controlplane,
    talos_machine_configuration_apply.controlplane
  ]

  for_each                    = azurerm_linux_virtual_machine.worker
  client_configuration        = talos_machine_secrets.talos_vm.client_configuration
  machine_configuration_input = data.talos_machine_configuration.talos_worker.machine_configuration
  endpoint                    = each.value.private_ip_address
  node                        = each.value.private_ip_address
}

#---------------------------------------------------------
# Start the bootstraping of the Talos Kubernetes Cluster
#---------------------------------------------------------
## Avoid race condition between talos_machine_configuration_apply and bootstrapping
resource "time_sleep" "timer2" {
  create_duration = "20s"
  depends_on = [talos_machine_configuration_apply.controlplane]
}

resource "talos_machine_bootstrap" "bootstrap_cluster" {
  depends_on           = [time_sleep.timer2]

  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  node                 = azurerm_public_ip.lb_pip.ip_address
  endpoint             = azurerm_public_ip.lb_pip.ip_address
  timeouts             = { create = "5m" }
}

## Collecting kubeconfig
resource "talos_cluster_kubeconfig" "kubeconfig" {
  depends_on           = [talos_machine_bootstrap.bootstrap_cluster]

  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  node                 = azurerm_public_ip.lb_pip.ip_address
  endpoint             = azurerm_public_ip.lb_pip.ip_address
}

resource "local_file" "talos_kubeconfig_file" {
  depends_on  = [talos_cluster_kubeconfig.kubeconfig]

  filename    = "/home/${var.CLOUD_USER}/kubeconfig/kubeconfig-${var.cluster_name}.yaml"
  directory_permission = "0740"
  file_permission      = "0640"
  content     = <<-EOF
    ${talos_cluster_kubeconfig.kubeconfig.kubeconfig_raw}
  EOF
}

## Collecting Talosconfig
resource "local_file" "talos_talosconfig_file" {
  depends_on  = [talos_cluster_kubeconfig.kubeconfig]

  filename    = "/home/${var.CLOUD_USER}/talosconfig/talosconfig-${var.cluster_name}.yaml"
  directory_permission = "0740"
  file_permission      = "0640"
  content     = <<-EOF
    ${data.talos_client_configuration.talosconfig.talos_config}
  EOF
}

#--------------------------------------------------
# Wait for Kubernetes to fully deploy
#--------------------------------------------------
resource "time_sleep" "timer3" {
  create_duration = "120s"
  depends_on = [local_file.talos_kubeconfig_file]
}

#--------------------------------------------------
# Ansible Configuration Management Code
#--------------------------------------------------
resource "terraform_data" "redeploy_cluster_post_configuration" {
  input = var.cluster_post_config_revision
}

resource "terraform_data" "cluster_post_configuration" {
  depends_on = [time_sleep.timer3]

  lifecycle {
    replace_triggered_by = [terraform_data.redeploy_cluster_post_configuration]
  }

  provisioner "local-exec" {
    command = <<EOF
      ${var.ANSIBLE_DEBUG_FLAG ? "ANSIBLE_DEBUG=1" : ""} ANSIBLE_PIPELINING=True ansible-playbook --timeout 60 \
      /home/${var.CLOUD_USER}/EVOCLOUD/Ansible/evok8s-admin-cluster.yml \
      --forks 10 \
      --inventory-file 127.0.0.1, \
      --user ${var.CLOUD_USER} --private-key ${var.PRIVATE_KEY_PAIR} \
      --vault-password-file /home/${var.CLOUD_USER}/EVOCLOUD/Ansible/secret-vault/ansible-vault-pass.txt \
      --ssh-common-args '-o 'StrictHostKeyChecking=no' -o 'ControlMaster=auto' -o 'ControlPersist=120s'' \
      --extra-vars 'ansible_secret=/home/${var.CLOUD_USER}/EVOCLOUD/Ansible/secret-vault/secret-store.yml cloud_user=${var.CLOUD_USER} idam_server_ip=${var.idam_server_ip} idam_short_hostname=${var.IDAM_SHORT_HOSTNAME} domain_tld=${var.DOMAIN_TLD} kube_cluster_name=${var.cluster_name} gtw_lb_ip=${azurerm_public_ip.lb_pip.ip_address} kc_app_realm=${var.KEYCLOAK_REALM} kc_hostname=${var.KEYCLOAK_SHORT_HOSTNAME} '
    EOF
    #Ansible logs
    environment = {
      ANSIBLE_LOG_PATH = "/${var.CLOUD_USER}/Logs/evok8s-admin-cluster-ansible.log"
    }
  }
}