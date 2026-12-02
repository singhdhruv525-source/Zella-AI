#!/bin/bash
# Release rehearsal for the seven locations files (QA-5): apply all in order on an isolated copy, roll all back in
# reverse, and check the database is exactly as before; then apply all again.
set -u
. "$(dirname "$0")/lib.sh"
loc_build ${ZT_DB:-zloc_rehearsal}
loc_people; B=$(mkbiz 'Test Rehearsal Co'); member "$B" "${U}01" owner > /dev/null
FILES=(zella_locations zella_location_reservations zella_location_pilot zella_location_lifecycle zella_location_go_live zella_location_book_anyway zella_location_time_zone)
BEFORE=$(snapshot)
for f in "${FILES[@]}"; do apply $f || bad "apply $f: $(apply_err $f)"; done
AFTER=$(snapshot); [ "$fails" = 0 ] && ok "all seven apply in order"
for f in "${FILES[@]}"; do apply $f || bad "second apply $f"; done
[ "$(snapshot)" = "$AFTER" ] && ok "all seven apply again with no change" || bad "second apply changed something"
for ((i=${#FILES[@]}-1; i>=0; i--)); do rollback ${FILES[$i]} || bad "rollback ${FILES[$i]}: $(rollback_err ${FILES[$i]})"; done
[ "$(snapshot)" = "$BEFORE" ] && ok "all seven roll back in reverse to exactly the state before" || bad "rollback not exact"
for f in "${FILES[@]}"; do apply $f || bad "re-apply $f"; done
[ "$(snapshot)" = "$AFTER" ] && ok "and apply again to the same state" || bad "re-apply differs"
[ "$(rollback_err zella_locations)" = ROLLBACK_ORDER ] && ok "rolling back out of order is refused" || bad "order"
loc_done
