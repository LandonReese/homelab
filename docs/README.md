# Docs index

Start here. Each doc has one job; when something changes, update the doc that owns it.

| Doc | Answers | Update it when |
|---|---|---|
| [architecture.md](architecture.md) | What runs where, how it's deployed, who can reach it, where data lives | anything is added, moved or removed |
| [apps.md](apps.md) | One row per app in `apps/`: purpose, URL, node, data | an app is added or removed (`make lint` enforces it) |
| [decisions.md](decisions.md) | Why things are the way they are, plus open questions | you make a choice someone might later question |
| [secrets.md](secrets.md) | Where every secret lives (never the values) | a secret is added, moved or rotated |
| [rebuild.md](rebuild.md) | Disaster recovery, step by step | a rebuild teaches you something |
| [audits/](audits/) | Point-in-time reviews, risks and their status | after a review; newest file name sorts last |
| [`inventory/homelab.env`](../inventory/homelab.env) | Host facts: IPs, hostnames, versions, domains | host facts change (scripts read it) |

## Conventions

- **Dates** are absolute (`2026-12-03`), never "last week".
- **Audits** are named `audits/YYYY-MM-DD-topic.md` and are not rewritten later; add a status
  column update or a new audit instead.
- **Decisions** go newest first in `decisions.md`, one `##` heading each: what, why, and what
  would change it.
- **No secret values** anywhere in docs. Name the secret and where it lives.
- Run `make lint` before committing; it checks Markdown structure and the app catalog too.
