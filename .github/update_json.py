from pathlib import Path
import re
import shutil
import sys

TARGET = Path(".github/update_json.py")
BACKUP = Path(".github/update_json.py.backup")

if not TARGET.exists():
    sys.exit("ERROR: Run this script from the GameCase repository root.")

source = TARGET.read_text(encoding="utf-8")
original = source

# Correct repository owner/name.
pattern = r'(?m)^(\s*)repo_url\s*=\s*["\'](?:github\.com/)?(?:Tiaoge-tou|Linea192)/GameCase["\']\s*$'

source, count = re.subn(
    pattern,
    r'\1repo_url = os.environ.get("GITHUB_REPOSITORY", "Linea192/GameCase")',
    source,
)

if count == 0 and 'os.environ.get("GITHUB_REPOSITORY"' not in source:
    sys.exit("ERROR: Could not identify repo_url assignment. No changes made.")

# Replace all references to the unavailable upstream.
source = source.replace(
    "Tiaoge-tou/GameCase",
    "{repo_url}"
)

# Make screenshot URLs dynamically use the fork.
source = source.replace(
    '"imageURL": "https://raw.githubusercontent.com/{repo_url}/main/screenshots/release-gc-v1.png"',
    '"imageURL": f"https://raw.githubusercontent.com/{repo_url}/main/screenshots/release-gc-v1.png"'
)

# Ensure release and commit URLs are f-strings.
source = source.replace(
    '"url": "https://github.com/{repo_url}/releases/tag/{tag}"',
    '"url": f"https://github.com/{repo_url}/releases/tag/{tag}"'
)

# Add a timeout to GitHub API calls.
source = source.replace(
    'requests.get(api_url, headers=headers)',
    'requests.get(api_url, headers=headers, timeout=30)'
)

source = source.replace(
    'requests.get(f"https://api.github.com/repos/{repo_url}/releases",\n                                headers={"Accept": "application/vnd.github+json"})',
    'requests.get(f"https://api.github.com/repos/{repo_url}/releases",\n                                headers={"Accept": "application/vnd.github+json"}, timeout=30)'
)

if source == original:
    print("No changes required.")
    sys.exit(0)

if not BACKUP.exists():
    shutil.copy2(TARGET, BACKUP)

TARGET.write_text(source, encoding="utf-8")

# Syntax check.
import ast
try:
    ast.parse(source)
except SyntaxError as error:
    TARGET.write_text(original, encoding="utf-8")
    sys.exit(f"Syntax error; original restored: {error}")

print("GameCase updater patched successfully.")
print("Repository: Linea192/GameCase")
print("Old upstream references replaced.")
print("Backup: .github/update_json.py.backup")
print("Python syntax validation passed.")

