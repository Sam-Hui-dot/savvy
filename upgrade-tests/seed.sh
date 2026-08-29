#!/bin/sh
set -eu

compose() {
    docker compose -f "$UPGRADEPROOF_COMPOSE_FILE" -p "$UPGRADEPROOF_PROJECT" "$@"
}

container_id="$(compose ps -q app)"
test -n "$container_id"
printf '%s\n' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/source.container-id"
docker inspect --format '{{.Config.Image}}' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/source.image-ref"
docker inspect --format '{{.Image}}' "$container_id" > "$UPGRADEPROOF_REPORT_DIR/source.image-id"
docker inspect --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Name}}{{end}}{{end}}' \
    "$container_id" > "$UPGRADEPROOF_REPORT_DIR/source.data-volume"

compose exec -T app php -r '
require "/var/www/html/vendor/autoload.php";
$app = require "/var/www/html/bootstrap/app.php";
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
$currency = App\Models\Currency::query()->where("code", "USD")->firstOrFail();
$account = App\Models\Account::query()->create([
    "name" => "UpgradeProof Checking",
    "type" => "bank",
    "currency_id" => $currency->id,
    "initial_balance" => "1250.00",
    "is_active" => true,
]);
$category = App\Models\Category::query()->create([
    "name" => "UpgradeProof Groceries",
    "type" => "expense",
    "icon" => "shopping-cart",
    "color" => "#4F46E5",
]);
App\Models\Transaction::query()->create([
    "type" => "expense",
    "account_id" => $account->id,
    "category_id" => $category->id,
    "amount" => "42.37",
    "description" => "UpgradeProof sentinel groceries",
    "date" => "2026-08-29",
]);
echo "seeded account, category, and expense transaction\n";
'
