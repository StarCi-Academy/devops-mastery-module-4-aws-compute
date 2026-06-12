#!/usr/bin/env python3
# spot-watcher.py — poll IMDSv2 for the spot interruption notice and drain.
#
# When AWS is about to reclaim a spot instance, the metadata endpoint
# /latest/meta-data/spot/instance-action returns 200 with
# {"action":"terminate","time":"<ISO-8601>"} about 2 minutes before the
# instance is forcibly terminated. A spot-aware worker MUST poll this, then
# checkpoint in-flight work inside that window. IMDSv2 (token) is mandatory.
import sys
import time

import requests

IMDS_TOKEN_URL = "http://169.254.169.254/latest/api/token"
IMDS_SPOT_URL = "http://169.254.169.254/latest/meta-data/spot/instance-action"


def get_token() -> str:
    # PUT a short-lived (60s) session token. IMDSv1 (no token) is disabled by
    # http_tokens = "required" on the instance, so this PUT is the only way in.
    resp = requests.put(
        IMDS_TOKEN_URL,
        headers={"X-aws-ec2-metadata-token-ttl-seconds": "60"},
        timeout=2,
    )
    resp.raise_for_status()
    return resp.text


def main() -> int:
    while True:
        token = get_token()
        resp = requests.get(
            IMDS_SPOT_URL,
            headers={"X-aws-ec2-metadata-token": token},
            timeout=2,
        )
        if resp.status_code == 200:
            print(f"INTERRUPTION NOTICE: {resp.json()}", file=sys.stderr)
            # -> drain in-flight work, commit checkpoint, exit gracefully.
            return 0
        # 404 = no interruption scheduled; keep polling every 5 seconds.
        time.sleep(5)


if __name__ == "__main__":
    sys.exit(main())
