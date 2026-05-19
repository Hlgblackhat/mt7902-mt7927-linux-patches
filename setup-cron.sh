#!/usr/bin/env bash
#
# setup-cron.sh - Set up automated daily checks for driver updates
#
# Usage:
#   ./setup-cron.sh          # Install cron job
#   ./setup-cron.sh --remove # Remove cron job
#

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
AUTO_CHECK="$SCRIPT_DIR/auto-check.sh"
CRON_LABEL="# MT7902/MT7927 auto-check"

if [ ! -f "$AUTO_CHECK" ]; then
    echo "ERROR: auto-check.sh not found at $AUTO_CHECK"
    exit 1
fi

case "${1:-}" in
    --remove)
        crontab -l 2>/dev/null | grep -v "$CRON_LABEL" | grep -v "^0 8 \* \* \* $AUTO_CHECK" | crontab - 2>/dev/null || true
        echo "Cron job removed."
        exit 0
        ;;
    --help|-h)
        echo "Usage: $0 [--remove|--help]"
        echo "  (no args)  Install daily check at 8:00 AM"
        echo "  --remove   Remove the cron job"
        exit 0
        ;;
esac

# Check if already installed
if crontab -l 2>/dev/null | grep -q "$CRON_LABEL"; then
    echo "Cron job already installed."
    echo "Current schedule: $(crontab -l 2>/dev/null | grep "$CRON_LABEL")"
    exit 0
fi

# Add cron job
(crontab -l 2>/dev/null; echo "$CRON_LABEL"; echo "0 8 * * * $AUTO_CHECK --notify >> $SCRIPT_DIR/auto-check.log 2>&1") | crontab -

echo "Cron job installed: daily check at 8:00 AM"
echo "Logs: $SCRIPT_DIR/auto-check.log"
echo ""
echo "To remove: $0 --remove"
