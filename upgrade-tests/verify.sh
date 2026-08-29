#!/bin/sh
set -eu

compose() {
    docker compose -f "$UPGRADEPROOF_COMPOSE_FILE" -p "$UPGRADEPROOF_PROJECT" "$@"
}

container_id="$(compose ps -q app)"
test -n "$container_id"
printf '%s\n' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/target.container-id"
docker inspect --format '{{.Config.Image}}' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/target.image-ref"
docker inspect --format '{{.Image}}' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/target.image-id"
docker inspect --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Name}}{{end}}{{end}}' \
    "$container_id" > "$UPGRADEPROOF_REPORT_DIR/target.data-volume"

test "$(cat "$UPGRADEPROOF_REPORT_DIR/source.image-ref")" = "truenormis/savvy:1.2.3"
case "$(cat "$UPGRADEPROOF_REPORT_DIR/target.image-ref")" in
    truenormis/savvy:upgradeproof-target-*) ;;
    *) exit 1 ;;
esac
test "$(cat "$UPGRADEPROOF_REPORT_DIR/source.image-id")" != \
    "$(cat "$UPGRADEPROOF_REPORT_DIR/target.image-id")"
test "$(cat "$UPGRADEPROOF_REPORT_DIR/source.container-id")" != "$container_id"
test "$(cat "$UPGRADEPROOF_REPORT_DIR/source.data-volume")" = \
    "$(cat "$UPGRADEPROOF_REPORT_DIR/target.data-volume")"

compose exec -T app php -r '
require "/var/www/html/vendor/autoload.php";
$app = require "/var/www/html/bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$transaction = App\Models\Transaction::query()
    ->with(["account.currency", "category"])
    ->where("description", "UpgradeProof sentinel groceries")
    ->sole();
$expected = [
    $transaction->type->value === "expense",
    $transaction->amount === "42.37",
    $transaction->date->toDateString() === "2026-08-29",
    $transaction->account->name === "UpgradeProof Checking",
    $transaction->account->currency->code === "USD",
    $transaction->account->initial_balance === "1250.00",
    number_format($transaction->account->current_balance, 2, ".", "") === "1207.63",
    $transaction->category->name === "UpgradeProof Groceries",
    $transaction->category->type === "expense",
    $transaction->category->color === "#4F46E5",
];
if (in_array(false, $expected, true)) {
    throw new RuntimeException("seeded finance state changed during upgrade");
}
$migrator = $app->make(Illuminate\Database\Migrations\Migrator::class);
$pending = array_diff(
    array_keys($migrator->getMigrationFiles(database_path("migrations"))),
    $migrator->getRepository()->getRan(),
);
if ($pending !== []) {
    throw new RuntimeException("pending migrations: ".implode(", ", $pending));
}
echo "finance state preserved; current migrations applied\n";
'
