#----------------------------------------------------------------------------------------------------
# INPUTS GLOBAL VARIABLES. All variables declare here must use the upper case naming convention
#----------------------------------------------------------------------------------------------------
inputs = {
  ###########################################################################
  # Miscellaneous Variables
  ###########################################################################
  DOMAIN_TLD      = "evocloud.dev"
  AZ_METADATA_NS = "169.254.169.254" #Changes depending on zone
  CLOUD_PLATFORM  = "azure"

  ###########################################################################
  # Common Variables
  ###########################################################################
  DEFAULT_TIMEZONE   = "America/Detroit"
  AZ_DEPLOY_RG       = "evocloud-deployment"
  AZ_PROJECT_ID      = "evocloud-dev"
  AZ_REGION          = "EAST US"
  #AZ_REGIONS         = ["us-east5-a", "us-east5-b", "us-east5-c"]
  AZ_STORAGE_RG      = "storage-rg"
  AZ_STORAGE_ACCT    = "evocloudstate"
  AZ_VPC             = "evocloud-vpc"
  BASE_AMI_NAME      = "https://www.googleapis.com/compute/v1/projects/geanttech-evocloud/global/images/evocloud-rocky8-b0-1-0"
  BASE_VOLUME_SIZE   = "100"
  BASE_VOLUME_10     = "10"
  BASE_VOLUME_20     = "20"
  BASE_VOLUME_50     = "50"
  BASE_VOLUME_200    = "200"
  BASE_VOLUME_250    = "250"
  CLOUD_USER         = "mlkroot"
  PUBLIC_KEY_PAIR    = "/etc/pki/tls/az-evocloud.pub"
  PRIVATE_KEY_PAIR   = "/etc/pki/tls/az-evocloud.pem"
  AZ_ACCESS_KEY      = "xxx-xxx-xxx"
  AZ_CLIENT_ID       = "xxx-xxx-xxx"
  AZ_CLIENT_SECRET   = "xxx-xxx-xxx"
  AZ_SUBSCRIPTION_ID = "xxx-xxx-xxx"
  AZ_TENANT_ID       = "xxx-xxx-xxx"

  ###########################################################################
  # Ansible/Automation Runtime Environment Configurations
  ###########################################################################
  ANSIBLE_DEBUG_FLAG  = false
  AUTOMATION_FOLDER   = "/opt/EVOCLOUD"
  AUTOMATION_LOGS     = "/opt/EVOCLOUD/Logs"

  ###########################################################################
  # Network Configurations
  ###########################################################################
  AZ_VPC_CIDR               = "10.10.0.0/16"
  DMZ_SUBNET_CIDR           = "10.10.10.0/24"
  ADMIN_SUBNET_CIDR         = "10.10.20.0/24"
  BACKEND_SUBNET_CIDR       = "10.10.30.0/24"
  #Cilium Loadbalancer LB-IPAM
  ADMIN_SUBNET_CIDR_LBIPAM  = "10.100.250.0/24"

  ###########################################################################
  # DMZ Controller Host
  ###########################################################################
  DEPLOYER_SHORT_HOSTNAME   = "evo-master"
  BASE_INSTALLER_IMG        = "evovm-os-8-10"
  DEPLOYER_PRIVATE_IP       = "10.10.10.5"
  DEPLOYER_INSTANCE_SIZE    = "Standard_D4s_v4"
  DEPLOYER_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # IDAM Identity and Access Management Server (FreeIPA)
  ###########################################################################
  IDAM_SHORT_HOSTNAME   = "evoidp"
  BASE_IPASERVER_IMG    = "evovm-os-8-10"
  IDAM_PRIVATE_IP       = "10.10.20.5"
  IDAM_INSTANCE_SIZE    = "Standard_D4s_v4"
  IDAM_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # IDAM Identity and Access Management Replica Server
  ###########################################################################
  IDAM_REPLICA_SHORT_HOSTNAME   = "evoidpr"
  IDAM_REPLICA_PRIVATE_IP       = "10.10.20.10"
  IDAM_REPLICA_INSTANCE_SIZE    = "Standard_D4s_v4"
  IDAM_REPLICA_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # Keycloak Single Sign On
  ###########################################################################
  KEYCLOAK_SHORT_HOSTNAME = "sso"
  KEYCLOAK_REALM          = "EvoCloud"

  ###########################################################################
  # Remote Desktop Server
  ###########################################################################
  RDP_SHORT_HOSTNAME   = "evodesktop"
  RDP_INSTANCE_SIZE    = "Standard_D4s_v4"
  RDP_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # Virtual Cloud Desktop
  ###########################################################################
  VCD_SHORT_HOSTNAME   = "evovdi"
  VCD_INSTANCE_SIZE    = "Standard_D4s_v4"
  VCD_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # EvoCode Enterprise Code Repository Platform (Gitlab)
  ###########################################################################
  EVOCODE_SHORT_HOSTNAME   = "evocode"
  EVOCODE_INSTANCE_SIZE    = "Standard_D4s_v4"
  EVOCODE_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # EvoCode Runner Code Executor for the EvoCode Platform (Gitlab-Runner)
  ###########################################################################
  EVOCODE_RUNNER_SHORT_HOSTNAME   = "evocode-runner"
  EVOCODE_RUNNER_INSTANCE_SIZE    = "Standard_D4s_v4"
  EVOCODE_RUNNER_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  ###########################################################################
  # Talos Kubernetes Cluster (Kubernetes)
  ###########################################################################
  #TALOS GPU IMG: https://factory.talos.dev/image/86a5d7c9beb23b4aea2777e44ca06c8c2ceea8a874ccd2b9a6743c4f734329e0/v1.11.6/oracle-amd64.raw.xz
  ## TALOS NON-GPU IMG: https://factory.talos.dev/image/96f8c146a67c80daad900d3fc1a6976fe11062321eee9ab6ae2a6aea88b2d26e/v1.11.6/AZ-amd64.raw.tar.gz
  TALOS_AMI_NAME              = "evok8s-os-1-11-5"
  TALOS_AMI_SOURCE            = "https://storage.cloud.google.com/evocloud-cnpg-cluster-backup/AZ-amd64.raw.tar.gz"

  #TALOS CONTROLPLANE NODES
  TALOS_CTRL_INSTANCE_SIZE    = "Standard_D4s_v4" #"e2-highcpu-8"
  TALOS_CTRL_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme
  TALOS_CTRL_NODES            = {
    node01 = "evok8s-cp01"
    node02 = "evok8s-cp02"
    node03 = "evok8s-cp03"
  }

  #TALOS WORKER NODES
  TALOS_WKLD_INSTANCE_SIZE      = "Standard_D4s_v4"
  TALOS_WKLD_BASE_VOLUME_TYPE   = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme
  TALOS_WKLD_EXTRA_VOLUME_TYPE  = "pd-balanced"
  TALOS_WKLD_NODES              = {
    node01 = {
      short_name = "evok8s-wk01"
      extra_volume = true
    }
    node02 = {
      short_name = "evok8s-wk02"
      extra_volume = true
    }
    node03 = {
      short_name = "evok8s-wk03"
      extra_volume = true
    }
    node04 = {
      short_name = "evok8s-wk04"
      extra_volume = true
    }
    node05 = {
      short_name = "evok8s-wk05"
      extra_volume = true
    }
    node06 = {
      short_name = "evok8s-wk06"
      extra_volume = true
    }
  }

  #TALOS LOADBALANCER NODE
  # DO NOT CHANGE THE NAMES IF NOT KEEPALIVED CONFIG WILL BREAK
  TALOS_LB_INSTANCE_SIZE    = "Standard_D4s_v4"
  TALOS_LB_BASE_VOLUME_TYPE = "pd-balanced" #pd-standard | pd-balanced | pd-ssd | pd-extreme

  # KUBE API LB NODES
  TALOS_LB_NAME = "evok8s-lb01"

  #TALOS_LB_NODES            = {
  #  node01 = "evok8s-lb01"
  #  node02 = "evok8s-lb02"
  #}

  #TALOS EXTRA KUBERNETES MANIFESTS
  TALOS_EXTRA_MANIFESTS     = {
    gateway_api_std       = "https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/standard-install.yaml"
    gateway_api_exp       = "https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/experimental-install.yaml"
    kubelet_serving_cert  = "https://raw.githubusercontent.com/alex1989hu/kubelet-serving-cert-approver/main/deploy/standalone-install.yaml"
    kube-metric_server    = "https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml"
    local-storage_class   = "https://raw.githubusercontent.com/evocloud-dev/evocloud-k8s-manifests/refs/heads/main/local-storageclass.yaml"
    kube-buildpack        = "https://github.com/buildpacks-community/kpack/releases/download/v0.16.1/release-0.16.1.yaml"
  }

  #TALOS STANDALONE
  TALOS_CTRL_STANDALONE_SIZE    = "Standard_D4s_v4"
  TALOS_STANDALONE_VOLUME_TYPE  = "pd-balanced"
  TALOS_CTRL_STANDALONE            = {
    node01 = "evok8s-workstation"
  }

}

#--------------------------------------------------
# Tfstate Remote State Storage
#--------------------------------------------------
remote_state {
  backend = "azurerm"
  config = {
    resource_group_name  = "storage-rg"
    storage_account_name = "evocloudstate"
    container_name       = "evo-deploy-tf-state"
    key                  = "${basename(get_parent_terragrunt_dir())}/${path_relative_to_include()}"
    access_key           = "xxx-xxx-xxx"
    tenant_id            = "xxx-xxx-xxx"
    subscription_id      = "xxx-xxx-xxx"
  }
}

#----------------------------------------------------------------------------------------------------
# TERRAFORM HOOKS
#----------------------------------------------------------------------------------------------------
terraform {
  before_hook "auto_init" {
    commands = ["validate", "plan", "apply", "destroy", "workspace", "output", "import"]
    execute  = ["terraform", "init"]
  }

  before_hook "before_hook" {
    commands     = ["apply"]
    execute      = ["/usr/bin/date"]
  }

  after_hook "after_hook" {
    commands     = ["apply"]
    execute      = ["/usr/bin/date"]
    run_on_error = false
  }
}