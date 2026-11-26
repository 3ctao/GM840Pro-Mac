# Security policy

## Reporting

Please do not open a public issue containing device serial numbers, raw USB
captures, personal paths or other sensitive data. Use GitHub's private
security advisory flow if the repository has it enabled, or contact the
maintainer listed in `AUTHORS.md` through their GitHub profile.

## Scope

This is a local USB configuration tool. It does not run a network service and
does not upload data. The meaningful security concerns are:

- writing malformed reports that leave the keyboard in a bad state;
- accidentally publishing proprietary firmware, driver binaries or captures;
- leaking local paths or device identifiers in screenshots and logs.

## Safe use

- Keep a saved local profile before writing macros or keymaps.
- Do not run `gm840ctl` raw/debug commands unless you understand the report
  layout.
- If a write fails, disconnect the keyboard and reconnect rather than repeating
  the same raw write.
- The software is provided under MIT License, without warranty.
