# Cloudflare WAF as code + origin lockdown

**Status: config only.** The Terraform has passed `terraform validate` in CI but has never been applied to a
real Cloudflare zone, so the rules' behaviour (429/403 responses, thresholds) is unverified.

## Contents

| Path | What it does |
| --- | --- |
| `terraform/main.tf` | Two `cloudflare_ruleset` resources (provider ~> 4.0): rate limit of 5 POST/min per IP on `/api/v1/auth/login` and `/api/v1/otp` with a 10-minute block, and a custom rule that blocks threat score > 40, non-Indonesia traffic (except `/health`), and `sqlmap`/`nikto` user agents |
| `scripts/sync_cloudflare_origin.py` | Downloads Cloudflare's published IPv4 list and writes `nginx/cloudflare-real-ip.conf` and `scripts/aws-sg-cloudflare-ingress.json`. It only writes files; it does not call AWS |
| `nginx/cloudflare-real-ip.conf` | Generated `set_real_ip_from` list + `real_ip_header CF-Connecting-IP` |
| `scripts/aws-sg-cloudflare-ingress.json` | Generated SG ingress block (TCP 443 from Cloudflare CIDRs only) |

## Usage

```bash
python3 scripts/sync_cloudflare_origin.py    # works from any directory

cd terraform
export CLOUDFLARE_API_TOKEN=...              # token with Zone WAF edit permission
terraform init
terraform plan -var zone_id=<your-zone-id>
```

## Limitations

- Rate-limit `characteristics` includes `cf.colo.id`, which Cloudflare requires; on some plans the period and
  mitigation timeout values are restricted, so `apply` may be rejected depending on the zone's plan.
- The geo rule blocks every country except Indonesia. Fine for a local demo app, wrong for most real sites.
- Only IPv4 ranges are written to the NGINX and SG files.
- The SG JSON is a payload to pass to `aws ec2 authorize-security-group-ingress --ip-permissions`, not an applied change.
