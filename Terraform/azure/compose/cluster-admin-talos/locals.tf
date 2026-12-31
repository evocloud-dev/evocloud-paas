
###############################################################################
# kube-apiserver OIDC (Keycloak ? Headlamp)
###############################################################################
locals {
  _k8s_minor   = tonumber(regex("^v?1\\.(\\d+)", var.kubernetes_version)[0])
  _talos_minor = tonumber(regex("^v?1\\.(\\d+)", var.talos_version)[0])

  # Talos >= 1.14 has a native KubeAuthenticationConfig document.
  # Switch this back to local._talos_minor >= 14 when
  # we migrate to new Talos paradigm
  #oidc_native = local._talos_minor >= 14
  oidc_native = false
  oidc_audiences = ["headlamp"]

  oidc_jwt_authenticator = {
    issuer = merge(
      {
        url       = "https://${var.KEYCLOAK_SHORT_HOSTNAME}.${var.DOMAIN_TLD}/auth/realms/${var.KEYCLOAK_REALM}"
        audiences = local.oidc_audiences
      },
      { for k, v in {
        audienceMatchPolicy  = length(local.oidc_audiences) > 1 ? "MatchAny" : null
        certificateAuthority = data.local_file.evoidp_ca.content == null ? null : "${trimspace(data.local_file.evoidp_ca.content)}\n"
      } : k => v if v != null },
    )

    claimValidationRules = [{
      expression = "has(claims.iat) && claims.exp - claims.iat <= 3600"
      message    = "token lifetime must not exceed 3600s"
    }]

    claimMappings = {
      username = { claim = "preferred_username", prefix = "oidc:" }
      groups   = { claim = "groups", prefix = "oidc:" }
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

# Locals for better variable manipulation
locals {
  trusted_roots_patch = yamlencode({
    apiVersion = "v1alpha1"
    kind = "TrustedRootsConfig"
    name = "evoidp-ca-certificate"
    certificates = data.local_file.evoidp_ca.content
  })

  talos_containerd_config = yamlencode({
    machine = {
      files = [
        {
          op          = "create"
          path        = "/etc/cri/conf.d/20-customization.part"
          content     = <<-EOT
            [plugins."io.containerd.cri.v1.images"]
              discard_unpacked_layers = false
            [plugins."io.containerd.cri.v1.runtime"]
              device_ownership_from_security_context = true
          EOT
        }
      ]
    }
  })

  dragonfly_p2p =   yamlencode({
    apiVersion   = "v1alpha1"
    kind         = "RegistryMirrorConfig"
    name         = "*"
    endpoints    = [{ url = "http://127.0.0.1:4001" }]
    skipFallback = false
  })
}