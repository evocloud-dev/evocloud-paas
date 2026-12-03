###############################################################################
# kube-apiserver OIDC (Keycloak ? Headlamp)
#
# Drop this file into the same Terraform root/module as your control-plane
# config_patches. Then add `local.apiserver_oidc_patch` to that list (see the
# bottom of this file).
###############################################################################

# Move these vars to variables.tf
variable "oidc_issuer_url" {
  description = "Keycloak realm issuer, byte-identical to the token's `iss`: https://<host>/realms/<realm> (no trailing slash)."
  type        = string

  validation {
    condition     = startswith(var.oidc_issuer_url, "https://") && !endswith(var.oidc_issuer_url, "/")
    error_message = "oidc_issuer_url must be https:// and have no trailing slash."
  }
}

variable "oidc_audiences" {
  description = "Accepted `aud` values. Headlamp forwards the ID token, so this must include the Headlamp client ID."
  type        = list(string)

  validation {
    condition     = length(var.oidc_audiences) > 0
    error_message = "At least one audience is required."
  }
}

variable "oidc_issuer_ca_pem" {
  description = "PEM CA that signed Keycloak's TLS cert (e.g. your IdM CA). Null = rely on the CAs in the kube-apiserver image."
  type        = string
  default     = null
}

variable "oidc_username_claim" {
  type    = string
  default = "preferred_username"
}

variable "oidc_groups_claim" {
  type    = string
  default = "groups"
}

variable "oidc_prefix" {
  description = "Prefix for OIDC usernames and groups. RBAC subjects must use it (e.g. oidc:k8s-admins)."
  type        = string
  default     = "oidc:"
}

variable "oidc_max_token_lifetime_seconds" {
  description = "Reject tokens with exp - iat above this. Must be >= the realm's Access Token Lifespan."
  type        = number
  default     = 3600
}


locals {
  _k8s_minor   = tonumber(regex("^v?1\\.(\\d+)", var.kubernetes_version)[0])
  _talos_minor = tonumber(regex("^v?1\\.(\\d+)", var.talos_version)[0])

  # Talos >= 1.14 has a native KubeAuthenticationConfig document.
  # Switch this back to local._talos_minor >= 14 when
  # we migrate to new Talos paradigm
  #oidc_native = local._talos_minor >= 14
  oidc_native = false

  oidc_jwt_authenticator = {
    issuer = merge(
      {
        url       = var.oidc_issuer_url
        audiences = var.oidc_audiences
      },
      { for k, v in {
        audienceMatchPolicy  = length(var.oidc_audiences) > 1 ? "MatchAny" : null
        certificateAuthority = var.oidc_issuer_ca_pem == null ? null : "${trimspace(var.oidc_issuer_ca_pem)}\n"
      } : k => v if v != null },
    )

    claimValidationRules = [{
      expression = "has(claims.iat) && claims.exp - claims.iat <= ${var.oidc_max_token_lifetime_seconds}"
      message    = "token lifetime must not exceed ${var.oidc_max_token_lifetime_seconds}s"
    }]

    claimMappings = {
      username = { claim = var.oidc_username_claim, prefix = var.oidc_prefix }
      groups   = { claim = var.oidc_groups_claim, prefix = var.oidc_prefix }
      uid      = { claim = "sub" }
    }

    userValidationRules = [
      {
        expression = "!user.username.startsWith('system:')"
        message    = "username cannot use the reserved system: prefix"
      },
      {
        expression = "user.groups.all(group, !group.startsWith('system:'))"
        message    = "groups cannot use the reserved system: prefix"
      },
    ]
  }

  # --- Talos >= 1.14: native multi-doc -------------------------------------
  _oidc_native_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind       = "KubeAuthenticationConfig"
    configuration = {
      # Talos' default: anonymous only for health endpoints.
      anonymous = {
        enabled    = true
        conditions = [{ path = "/livez" }, { path = "/readyz" }, { path = "/healthz" }]
      }
      jwt = [local.oidc_jwt_authenticator]
    }
  })

  # --- Talos < 1.14: file + mount + flag (changes need a reboot) ------------
  _oidc_file_content = yamlencode({
    apiVersion = local._k8s_minor >= 34 ? "apiserver.config.k8s.io/v1" : "apiserver.config.k8s.io/v1beta1"
    kind       = "AuthenticationConfiguration"
    jwt        = [local.oidc_jwt_authenticator]
  })
  # Content-hashed name: op=create never overwrites, so changes get a new file.
  _oidc_file_name = "authentication-config-${substr(sha256(local._oidc_file_content), 0, 12)}.yaml"

  _oidc_file_patch = yamlencode({
    machine = {
      files = [{
        content     = local._oidc_file_content
        permissions = 420 # 0o644 - apiserver runs non-root; file holds no secrets
        path        = "/var/etc/kubernetes/authn/${local._oidc_file_name}"
        op          = "create"
      }]
    }
    cluster = {
      apiServer = {
        extraArgs = {
          authentication-config = "/etc/kubernetes/authn/${local._oidc_file_name}"
        }
        extraVolumes = [{
          hostPath  = "/var/etc/kubernetes/authn"
          mountPath = "/etc/kubernetes/authn"
          readonly  = true
        }]
      }
    }
  })

  apiserver_oidc_patch = local.oidc_native ? local._oidc_native_patch : local._oidc_file_patch
}

# --------------------------------------- non-blocking pre-flight (warning only)
# Needs hashicorp/http in required_providers. Delete this block if you'd rather
# not add the provider.
#check "oidc_issuer_matches_discovery" {
#  data "http" "oidc_discovery" {
#    url         = "${var.oidc_issuer_url}/.well-known/openid-configuration"
#    ca_cert_pem = var.oidc_issuer_ca_pem
#  }

#  assert {
#    condition     = try(jsondecode(data.http.oidc_discovery.response_body).issuer, "") == var.oidc_issuer_url
#    error_message = "Keycloak advertises a different issuer than oidc_issuer_url; every token would be rejected."
#  }
#}

# ---------------------------------------------------------- wiring (edit yours)
#
# In your existing control-plane config:
#
#   config_patches = [
#     yamlencode({
#       machine = { ... }        # unchanged
#       cluster = { ... }        # unchanged
#     }),
#     local.apiserver_oidc_patch,   # <-- add this line
#   ]
#
# Control plane only - don't add it to the worker config_patches.
