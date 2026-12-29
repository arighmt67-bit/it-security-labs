terraform {
  required_version = ">= 1.5.0"
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 4.0"
    }
  }
}

variable "zone_id" {
  description = "Cloudflare Zone ID of the domain to protect"
  type        = string
}

# ------------------------------------------------------------
# 1. RATE LIMITING: Proteksi Endpoint Sensitif (Auth / Login / OTP)
# Mitigasi: MITRE T1110 (Brute Force / Credential Stuffing)
# ------------------------------------------------------------
resource "cloudflare_ruleset" "rate_limiting_auth" {
  zone_id     = var.zone_id
  name        = "Auth API rate limiting"
  description = "Limit brute force / credential stuffing on login and OTP endpoints"
  kind        = "zone"
  phase       = "http_ratelimit"

  rules {
    action = "block"
    ratelimit {
      characteristics     = ["cf.colo.id", "ip.src"]
      period              = 60
      requests_per_period = 5
      mitigation_timeout  = 600
    }
    expression  = "(http.request.uri.path contains \"/api/v1/auth/login\" or http.request.uri.path contains \"/api/v1/otp\") and http.request.method eq \"POST\""
    description = "Block IP if more than 5 POST requests to /auth/login or /otp within 1 minute"
    enabled     = true
  }
}

# ------------------------------------------------------------
# 2. CUSTOM WAF: Geo-blocking & Tor Exit Nodes / Threat Score
# Mitigasi: MITRE T1090 (Proxy / Anonymization) & T1190 (Exploit Public-Facing App)
# ------------------------------------------------------------
resource "cloudflare_ruleset" "waf_custom_security" {
  zone_id     = var.zone_id
  name        = "Custom WAF rules"
  description = "Block high-risk traffic, Tor nodes, and malicious user agents"
  kind        = "zone"
  phase       = "http_request_firewall_custom"

  rules {
    action      = "block"
    expression  = "(cf.threat_score gt 40) or (ip.geoip.country ne \"ID\" and not http.request.uri.path contains \"/health\") or (http.user_agent contains \"sqlmap\" or http.user_agent contains \"nikto\")"
    description = "Block requests with high threat score, non-ID traffic (except /health), or known scanner User-Agents"
    enabled     = true
  }
}
