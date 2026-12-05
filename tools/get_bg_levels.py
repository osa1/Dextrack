#!/usr/bin/env python3

import re
import requests
import sys

# Example program, printing last 10 bg levels.
#
# Run with `python3 <program> <Dexcom login> <Dexcom password>`.
#
# <Dexcom login> can be:
#
# - The account ID (a UUID, e.g. from get_account_id.py). This skips the
#   username lookup entirely.
#
# - A username, email address, or phone number. Phone numbers need to be in
#   international format with a leading '+', e.g. +447123456789.

# https://github.com/StephenBlackWasAlreadyTaken/xDrip/issues/182
APPLICATION_ID = "d89443d2-327c-4a6f-89e5-496bbb0317db"

# Outside US. US accounts use https://share2.dexcom.com, Japan uses
# https://share.dexcom.jp.
BASE_URL = "https://shareous1.dexcom.com/ShareWebServices/Services"

# Returned as account/session id when login fails.
NULL_UUID = "00000000-0000-0000-0000-000000000000"

UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.IGNORECASE
)


def post(endpoint, **kwargs):
    response = requests.post(f"{BASE_URL}/{endpoint}", **kwargs)
    body = response.json()
    if response.status_code != 200:
        sys.exit(f"{endpoint} failed (HTTP {response.status_code}): {body}")
    return body


login = sys.argv[1]
password = sys.argv[2]

if UUID_RE.match(login):
    account_id = login
else:
    account_id = post(
        "General/AuthenticatePublisherAccount",
        json={
            "accountName": login,
            "password": password,
            "applicationId": APPLICATION_ID,
        },
    )
    if account_id == NULL_UUID:
        sys.exit("AuthenticatePublisherAccount failed: invalid login or password")

print("Account id = %s" % account_id)

session_id = post(
    "General/LoginPublisherAccountById",
    json={
        "accountId": account_id,
        "password": password,
        "applicationId": APPLICATION_ID,
    },
)

if session_id == NULL_UUID:
    sys.exit("LoginPublisherAccountById failed: invalid account id or password")

print("Session id = %s" % session_id)

bg_data = post(
    f"Publisher/ReadPublisherLatestGlucoseValues?sessionId={session_id}&minutes=1440&maxCount=10",
)

print(bg_data)
