"""Fill an empty Astra Ledger database with made-up records.

For screenshots and manual testing on a debug build only. Every name and
amount here is invented; nothing is read from `data/`.

    python scripts/demo_data.py path/to/movements.db [YYYY-MM-DD]

The database must have been created by the app and hold no records.
"""

import json
import random
import sqlite3
import sys
import uuid
from datetime import date, datetime, timedelta, timezone

# Salary per month in earlier years, newest first.
EARLIER_SALARIES = [45000, 42500, 40000, 37000]
TAIPEI = timezone(timedelta(hours=8))
EXPENSE, INCOME = 0, 1
MONTHS = 14

# name, picture, records per month, lowest, highest, titles
EXPENSES = [
    ("外食", "bento", 26, 80, 260, ["午餐", "晚餐", "牛肉麵", "便當", "早午餐"]),
    ("飲料", "tea", 11, 45, 95, ["珍珠奶茶", "美式咖啡", "拿鐵"]),
    ("買菜", "groceries", 5, 180, 620, ["超市", "水果"]),
    ("交通", "train", 9, 20, 150, ["捷運", "公車", "計程車"]),
    ("衣服", "tshirt", 1, 490, 1980, ["外套", "T 恤"]),
    ("AI 訂閱", "ai", 1, 650, 650, ["月費"]),
    ("娛樂", "popcorn", 3, 150, 680, ["電影", "桌遊", "展覽"]),
    ("貓咪", "cat", 2, 260, 900, ["貓砂", "罐頭"]),
    ("水電網路", "utilities", 1, 1300, 2100, ["帳單"]),
]


def main():
    path = sys.argv[1]
    today = date.fromisoformat(sys.argv[2]) if len(sys.argv) > 2 else date.today()
    rng = random.Random(7)
    db = sqlite3.connect(path)
    if db.execute("SELECT count(*) FROM records").fetchone()[0]:
        sys.exit("This database already has records; nothing was changed.")

    profile = db.execute("SELECT id FROM profiles WHERE is_default = 1").fetchone()[0]
    wallet = db.execute("SELECT id FROM wallets WHERE is_default = 1").fetchone()[0]

    def category(name, sticker, kind, order):
        db.execute(
            "INSERT OR IGNORE INTO categories"
            " (name, category_type, icon_emoji, sort_order) VALUES (?, ?, ?, ?)",
            (name, kind, f"sticker:{sticker}", order),
        )

    def record(day, hour, value, title, name, kind, allocation=None):
        if day > today:
            return
        at = datetime(day.year, day.month, day.day, hour, rng.randrange(60), tzinfo=TAIPEI)
        db.execute(
            "INSERT INTO records (id, datetime, timezone, value, title,"
            " category_name, category_type, wallet_id, profile_id, allocation)"
            " VALUES (?, ?, 'Asia/Taipei', ?, ?, ?, ?, ?, ?, ?)",
            (
                str(uuid.UUID(int=rng.getrandbits(128), version=4)),
                int(at.timestamp() * 1000),
                value, title, name, kind, wallet, profile, allocation,
            ),
        )

    items = 0

    def item(kind, key, **data):
        nonlocal items
        items += 1
        db.execute(
            "INSERT INTO finance_items (profile_id, id, kind, position, data)"
            " VALUES (?, ?, ?, ?, ?)",
            (profile, key, kind, items, json.dumps(data, ensure_ascii=False)),
        )

    def month_start(back):
        index = today.year * 12 + today.month - 1 - back
        return date(index // 12, index % 12 + 1, 1)

    for order, (name, sticker, *_) in enumerate(EXPENSES):
        category(name, sticker, EXPENSE, order)
    category("房租", "rent", EXPENSE, len(EXPENSES))
    category("旅遊", "plane", EXPENSE, len(EXPENSES) + 1)
    category("薪水", "salary", INCOME, 0)
    category("獎金", "bonus", INCOME, 1)
    category("股息", "dividend", INCOME, 2)

    for back in range(MONTHS):
        index = today.year * 12 + today.month - 1 - back
        year, month = index // 12, index % 12 + 1
        days = (date(year + month // 12, month % 12 + 1, 1) - date(year, month, 1)).days
        record(date(year, month, 1), 9, -12000, "房租", "房租", EXPENSE)
        record(date(year, month, 5), 10, 48000, "月薪", "薪水", INCOME)
        if month in (1, 7):
            record(date(year, month, 20), 10, 20000, "半年獎金", "獎金", INCOME)
        for name, _, times, low, high, titles in EXPENSES:
            for _ in range(times):
                step = 1 if low < 100 else 10
                amount = rng.randrange(low // step, high // step + 1) * step
                record(
                    date(year, month, rng.randint(1, days)),
                    rng.choice([8, 12, 13, 18, 19]),
                    -amount, rng.choice(titles), name, EXPENSE,
                )
    for back in range(MONTHS, MONTHS + 12 * len(EARLIER_SALARIES)):
        pay = EARLIER_SALARIES[(back - MONTHS) // 12]
        record(month_start(back).replace(day=5), 10, pay, "月薪", "薪水", INCOME)

    trip = month_start(2)
    record(trip.replace(day=11), 20, -9800, "花蓮民宿", "旅遊", EXPENSE)
    record(trip.replace(day=18), 9, -2180, "火車票", "旅遊", EXPENSE)
    record(trip.replace(day=19), 12, -1650, "賞鯨", "旅遊", EXPENSE)
    for back, symbol, amount in ((1, "0050", 1000), (5, "0050", 860), (2, "2330", 300),
                                 (5, "2330", 250), (8, "2330", 250), (11, "0050", 800)):
        record(month_start(back).replace(day=16), 9, amount, "現金股利", "股息", INCOME,
               f"stock:{symbol}")

    # Deposits are followed for half a year; the monthly transfers into the
    # funds are left to the app, which books them on the first start.
    start = month_start(6)
    first = start.isoformat()
    item("account", "account", base=236000, since=first,
         checked_on=today.isoformat(), monthly_income=48000)
    fund = dict(target=None, resets_from=None, target_months=6, monthly_from=first,
                started_on=first, categories={})
    item("fund", "reserve", **{**fund, "name": "", "sticker": "umbrella", "monthly": 6000})
    item("fund", "trip", **{**fund, "name": "旅遊基金", "sticker": "plane",
                            "monthly": 4000, "target": 60000, "categories": {"旅遊": first}})
    item("fund", "fun", **{**fund, "name": "娛樂基金", "sticker": "popcorn",
                           "monthly": 1500, "categories": {"娛樂": first}})
    for name, amount in (("reserve", 66000), ("trip", 21000), ("fun", 1200)):
        item("move", f"start-{name}", fund=name, amount=amount, day=first, reason="manual")
    db.execute(
        "INSERT INTO budgets (name, target_amount, budget_type, start_date,"
        " recurrent_period, profile_id, timezone)"
        " VALUES ('每月預算', 26000, 0, ?, 2, ?, 'Asia/Taipei')",
        (int(datetime(start.year, start.month, 1, tzinfo=TAIPEI).timestamp() * 1000), profile),
    )

    item("wish", "laptop", name="新筆電", sticker="digital", price=42900, fund=None, bought_on=None)
    item("wish", "japan", name="東京五天", sticker="plane", price=52000, fund="trip", bought_on=None)
    item("wish", "camera", name="底片相機", sticker="camera", price=8600, fund=None, bought_on=None)

    # Prices stay empty: they arrive with the update button.
    bought = month_start(16)
    for symbol, name in (("0050", "元大台灣50"), ("2330", "台積電"), ("00679B", "元大美債20年")):
        item("stock", symbol, name=name, price=None, priced_on=None)
    for key, symbol, side, shares, price, fees, day in (
        ("t1", "0050", "owned", 1000, 72.4, 0, bought),
        ("t2", "2330", "owned", 50, 1480, 0, bought),
        ("t3", "00679B", "owned", 1000, 28.6, 0, bought),
        ("t4", "0050", "buy", 200, 84.2, 24, month_start(3).replace(day=8)),
        ("t5", "2330", "sell", 10, 2080, 92, month_start(1).replace(day=12)),
    ):
        item("trade", key, symbol=symbol, side=side, shares=shares, price=price,
             fees=fees, day=day.isoformat())
    item("asset", "gold", name="黃金存摺", value=28500, updated_on=first)

    for key, goal, target, name, reached in (
        ("m1", "assets", 500000, "", month_start(1).replace(day=12).isoformat()),
        ("m2", "assets", 1000000, "", None),
        ("m3", "reserve", 6, "", None),
        ("m4", "custom", 0, "第一次自己報稅", None),
    ):
        item("milestone", key, goal=goal, target=target, name=name,
             reached_on=reached, celebrated=reached is not None)
    db.commit()
    print(db.execute("SELECT count(*) FROM records").fetchone()[0], "records added")


if __name__ == "__main__":
    main()
