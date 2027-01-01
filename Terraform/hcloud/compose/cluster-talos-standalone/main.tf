#--------------------------------------------------
# EvoCloud Workstation
#--------------------------------------------------
data "hcloud_image" "evok8s" {
  with_selector = "name=${var.TALOS_AMI_NAME}" #The Talos Machine Image must be tagged with the name label
  most_recent   = true
}

resource "hcloud_firewall" "evok8s_wks_firewall" {
  name = "evok8s-std-firewall"
  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "443"
    source_ips = [
      "0.0.0.0/0"
    ]
  }

  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "6443"
    source_ips = [
      "0.0.0.0/0"
    ]
  }

  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "50000-50001"
    source_ips = [
      "0.0.0.0/0"
    ]
  }

  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "30000-32767"
    source_ips = [
      "0.0.0.0/0"
    ]
  }

  rule {
    direction = "in"
    protocol  = "icmp"
    source_ips = [
      "0.0.0.0/0"
    ]
  }
}

resource "hcloud_server" "talos_ctrlplane" {
  for_each    = var.TALOS_CTRL_STANDALONE
  name        = format("%s", each.value)
  server_type = var.TALOS_CTRL_STANDALONE_SIZE
  location    = var.HCLOUD_REGION
  image       = data.hcloud_image.evok8s.id

  # This gets you an public ipv4 primary ip
  public_net {
    ipv4_enabled = true
    ipv6_enabled = false
  }

  # Attach to private ipv4 ip
  network {
    network_id = var.dmz_subnet_id
    #There is a bug with Terraform 1.4+ which causes the network to be detached & attached on every apply. Set alias_ips = []
    alias_ips = [] #Bug: https://github.com/hetznercloud/terraform-provider-hcloud/issues/650#issuecomment-1497160625
  }

  # Firewall attached to the VM_SERVER
  firewall_ids = [hcloud_firewall.evok8s_wks_firewall.id]
}

## Create and Attach an Extra Volume
resource "hcloud_volume" "extra_disk" {
  for_each = var.TALOS_CTRL_STANDALONE

  name     = "${hcloud_server.talos_ctrlplane[each.key].name}-extra-volume"
  size     = var.BASE_VOLUME_200
  location = hcloud_server.talos_ctrlplane[each.key].location
  labels = {
    "managed-by"  = "EvoCloud"
    "attached-to" = hcloud_server.talos_ctrlplane[each.key].name
  }
}

# HCLOUD_VOLUME_ATTACHMENT Resource
resource "hcloud_volume_attachment" "disk_attachment" {
  for_each = var.TALOS_CTRL_STANDALONE

  volume_id = hcloud_volume.extra_disk[each.key].id
  server_id = hcloud_server.talos_ctrlplane[each.key].id
  automount = false #This attaches a raw disk to the server
}

#--------------------------------------------------
# Configuring Talos Kubernetes Cluster
#--------------------------------------------------
## Generate machine secrets for Talos Kubernetes Cluster.
resource "talos_machine_secrets" "talos_vm" {}

## Generate the Talos client configuration
data "talos_client_configuration" "talosconfig" {
  cluster_name         = var.cluster_name
  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  endpoints            = [for xvalue in hcloud_server.talos_ctrlplane : xvalue.ipv4_address]
  nodes = concat(
    [for xvalue in hcloud_server.talos_ctrlplane : xvalue.ipv4_address]
  )
}

## Generate the Controlplane configuration and instantiate the Talos Controlplane VMs
data "talos_machine_configuration" "talos_controlplane" {
  depends_on = [hcloud_server.talos_ctrlplane]

  cluster_name       = var.cluster_name
  cluster_endpoint   = "https://${hcloud_server.talos_ctrlplane["node01"].ipv4_address}:6443"
  machine_type       = "controlplane"
  machine_secrets    = talos_machine_secrets.talos_vm.machine_secrets
  talos_version      = var.talos_version
  kubernetes_version = var.kubernetes_version
  docs               = false
  examples           = false

  config_patches = local.talos_controlplane_patches
}

resource "talos_machine_configuration_apply" "controlplane" {
  depends_on = [data.talos_machine_configuration.talos_controlplane, hcloud_volume_attachment.disk_attachment]

  for_each                    = hcloud_server.talos_ctrlplane
  client_configuration        = talos_machine_secrets.talos_vm.client_configuration
  machine_configuration_input = data.talos_machine_configuration.talos_controlplane.machine_configuration
  endpoint                    = each.value.ipv4_address
  node                        = each.value.ipv4_address
}

## Start the bootstraping of the Talos Kubernetes Cluster
resource "talos_machine_bootstrap" "bootstrap_cluster" {
  depends_on = [talos_machine_configuration_apply.controlplane]

  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  endpoint             = hcloud_server.talos_ctrlplane["node01"].ipv4_address
  node                 = hcloud_server.talos_ctrlplane["node01"].ipv4_address
}

## Collect the Talos Kubeconfig
resource "talos_cluster_kubeconfig" "kubeconfig" {
  depends_on = [
    talos_machine_bootstrap.bootstrap_cluster
  ]

  client_configuration = talos_machine_secrets.talos_vm.client_configuration
  endpoint             = hcloud_server.talos_ctrlplane["node01"].ipv4_address
  node                 = hcloud_server.talos_ctrlplane["node01"].ipv4_address
}

#--------------------------------------------------
# Write out Kubeconfig and Talosconfig to a file
#--------------------------------------------------
resource "local_file" "talos_kubeconfig_file" {
  depends_on = [talos_cluster_kubeconfig.kubeconfig]

  filename             = "/home/${var.CLOUD_USER}/kubeconfig/kubeconfig-${var.cluster_name}.yaml"
  directory_permission = "0740"
  file_permission      = "0640"
  content              = <<-EOF
    ${talos_cluster_kubeconfig.kubeconfig.kubeconfig_raw}
  EOF
}

resource "local_file" "talos_talosconfig_file" {
  depends_on = [talos_cluster_kubeconfig.kubeconfig]

  filename             = "/home/${var.CLOUD_USER}/talosconfig/talosconfig-${var.cluster_name}.yaml"
  directory_permission = "0740"
  file_permission      = "0640"
  content              = <<-EOF
    ${data.talos_client_configuration.talosconfig.talos_config}
  EOF
}
