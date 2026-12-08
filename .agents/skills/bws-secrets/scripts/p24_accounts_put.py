#!/usr/bin/env python3
"""Add or replace ONE Przelewy24 account in the bws secret kw-app-production-p24-accounts.

The secret is a JSON object {category: {"pos_id": <P24 account id>, "api_key": "<Klucz API>"}}. Run it once per
account; accounts already in the secret are kept. The API key is typed at a hidden prompt (or piped on stdin) and is
never printed: the output only has the bws id, the categories present and the key length.

    python3 .agents/skills/bws-secrets/scripts/p24_accounts_put.py trainings
    python3 .agents/skills/bws-secrets/scripts/p24_accounts_put.py trainings --dry-run   # no bws calls

Needs BWS_ACCESS_TOKEN in the environment. See .agents/skills/bws-secrets/SKILL.md.
"""
import getpass
import json
import re
import subprocess
import sys

PROJECT = '155e4846-7d36-468d-9891-b3da010aaf94'
NAME = 'kw-app-production-p24-accounts'
NOTE = ('Przelewy24 REST credentials per account (JSON: category -> pos_id + api_key). Env P24_ACCOUNTS. '
        'Read by the payout sync; the API key can also register and refund transactions.')
# P24 "ID konta" (= REST login) per category, from the P24 panel "Lista kont" (2026-12-07).
ACCOUNTS = {
    'fees': 208536,             # Klub Wysokogorski Krakow            (Dotpay 447543)
    'trainings': 208537,        # ... szkolenia                       (Dotpay 216756)
    'donations': 208538,        # ... darowizny                       (Dotpay 222775)
    'reservations': 208539,     # ... wypozyczalnia                   (Dotpay 318317)
    'donations_other': 208540,  # Darowizna na rzecz KW Krakow        (Dotpay 456778)
    'club_trips': 208541,       # ... Organizacja wyjazdow klubowych  (Dotpay 487661)
}


def bws(*args, hide=()):
    result = subprocess.run(['bws', *args], capture_output=True, text=True)
    if result.returncode:
        message = result.stderr.strip()
        for secret in hide:
            message = message.replace(secret, '***')
        raise SystemExit('bws failed: ' + message[:300])
    return result.stdout


def find_existing():
    items = json.loads(bws('secret', 'list', PROJECT, '-o', 'json'))
    return next((item for item in items if item['key'] == NAME), None)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    dry_run = '--dry-run' in sys.argv
    if len(args) != 1 or args[0] not in ACCOUNTS:
        raise SystemExit('usage: p24_accounts_put.py <' + '|'.join(ACCOUNTS) + '> [--dry-run]')
    category = args[0]

    api_key = getpass.getpass('Klucz API for %s (P24 account %s): ' % (category, ACCOUNTS[category])).strip()
    if not api_key or re.search(r'\s', api_key):
        raise SystemExit('empty key or key contains whitespace, nothing saved')
    if not re.fullmatch(r'[0-9a-f]{32}', api_key):
        print('note: the key is %d chars, not 32 hex; saving anyway, check you copied "Klucz API"' % len(api_key))

    accounts = {}
    existing = None if dry_run else find_existing()
    if existing:
        accounts = json.loads(json.loads(bws('secret', 'get', existing['id']))['value'])
    accounts[category] = {'pos_id': ACCOUNTS[category], 'api_key': api_key}
    value = json.dumps(accounts, separators=(',', ':'))

    if dry_run:
        print('dry run, nothing saved:', sorted(accounts), 'pos_id', accounts[category]['pos_id'], 'key len', len(api_key))
        return
    if existing:
        bws('secret', 'edit', existing['id'], '--value', value, hide=(api_key, value))
        secret_id = existing['id']
    else:
        created = json.loads(bws('secret', 'create', NAME, value, PROJECT, '--note', NOTE, hide=(api_key, value)))
        secret_id = created['id']
    print('saved', secret_id, NAME, 'categories', sorted(accounts), 'key len', len(api_key))


if __name__ == '__main__':
    main()
