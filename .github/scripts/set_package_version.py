"""Read or set the version of the package defined in matlab.toml.

Usage:
    python3 set_package_version.py            prints the version
    python3 set_package_version.py 1.2.3      sets the version to 1.2.3

matlab.toml defines one [[package]] table. The version line of that table is
replaced in place, so comments and formatting in the rest of the file stay as
they are. tomllib parses the file afterwards to check the result.
"""

import re
import sys
import tomllib

PROJECT_FILE = "matlab.toml"
VERSION_PATTERN = re.compile(r"^\d+\.\d+\.\d+$")


def read_version(text):
    packages = tomllib.loads(text).get("package", [])
    if len(packages) != 1:
        sys.exit(f"{PROJECT_FILE} must define exactly one [[package]] table, found {len(packages)}.")
    return packages[0]["version"]


def set_version(text, version):
    lines = text.splitlines(keepends=True)
    in_package = False
    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("["):
            in_package = stripped == "[[package]]"
        elif in_package and re.match(r"^version\s*=", stripped):
            ending = line[len(line.rstrip("\r\n")):]
            lines[index] = f'version = "{version}"{ending}'
            return "".join(lines)
    sys.exit(f"{PROJECT_FILE} has no version line in its [[package]] table.")


def main():
    with open(PROJECT_FILE, "rb") as file:
        text = file.read().decode("utf-8")
    if len(sys.argv) == 1:
        print(read_version(text))
        return
    version = sys.argv[1]
    if not VERSION_PATTERN.match(version):
        sys.exit(f"Version '{version}' is not in major.minor.patch form.")
    updated = set_version(text, version)
    if read_version(updated) != version:
        sys.exit(f"Setting the version in {PROJECT_FILE} did not take effect.")
    with open(PROJECT_FILE, "wb") as file:
        file.write(updated.encode("utf-8"))
    print(f"Set the package version in {PROJECT_FILE} to {version}")


if __name__ == "__main__":
    main()
