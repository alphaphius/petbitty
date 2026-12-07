# Source this file from a project-root build/check script.
app_support=()
for app_source in Sources/PetbittyApp/*.swift; do
  case "$app_source" in
    */PetbittyApp.swift|*/SettingsView.swift) ;;
    *) app_support+=("$app_source") ;;
  esac
done
