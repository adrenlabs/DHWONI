# Third-party Dependency Policy

## 1. Approved licenses

Dhwoni may adopt third-party components only when the exact component version and all distributed/transitive dependencies are verified as one of:

- MIT License
- Apache License, Version 2.0

Do not infer a license from a repository topic, README badge, package metadata alone, or a similarly named project. Inspect the license file and the exact version/tag/commit being adopted.

## 2. Not approved without explicit owner approval

Do not introduce:
- GPL or AGPL
- LGPL
- MPL, EPL, or other copyleft licenses
- Non-commercial or research-only licenses
- Source-available licenses that restrict commercial use
- Proprietary components
- Unknown, missing, ambiguous, or conflicting licenses

A dependency with mixed licensing or separately licensed optional modules must be evaluated at the exact module/file level. If the distribution scope is unclear, reject it until clarified.

## 3. Required review before adoption

For every candidate, record:
- Component name and purpose
- Canonical repository and website
- Exact version, release tag, or commit SHA
- License identifier and link to the actual license text
- Copyright holder(s)
- Direct dependencies and relevant transitive dependencies
- Platform and architecture support
- Maintenance/activity and known security issues
- Whether source is vendored, statically linked, dynamically linked, or fetched at build time
- Local modifications and patches
- Required attribution, NOTICE, patent, and redistribution obligations

Do not add the dependency until the review is complete.

## 4. MIT requirements

When redistributing MIT-licensed code, retain the copyright and permission notice in copies or substantial portions of the software. Include the license text in the app's third-party notices where appropriate.

## 5. Apache-2.0 requirements

When redistributing Apache-2.0 code:
- Include a copy of the license.
- Mark modified files with prominent notices where required by the license.
- Retain applicable copyright, patent, trademark, and attribution notices.
- Include applicable NOTICE file contents in a readable third-party notices location.
- Do not imply that the license grants trademark rights.

Apache-2.0 includes an express patent license subject to its terms and termination provisions. Do not remove upstream notices.

## 6. Commercial and closed-source compatibility

MIT and Apache-2.0 generally permit commercial use and inclusion in proprietary/closed-source applications, subject to their conditions. This does not automatically license Dhwoni's own code to the public.

The repository is public, but Dhwoni's original source code remains under its copyright holder's default rights unless a separate project license is deliberately added.

## 7. Repository records

Maintain:
- `THIRD_PARTY_NOTICES.md` — human-readable notices for shipped components.
- `docs/DEPENDENCY_INVENTORY.md` — exact versions, source URLs, licenses, hashes/commits, platforms, linkage, modifications, and review status.

Every dependency update requires a fresh license and compatibility review.

## 8. No assumptions

A license review is not legal advice. Escalate ambiguous, dual-licensed, patent-sensitive, trademark-sensitive, or redistributed-content questions for qualified legal review.
