"""Fill an empty Astra Ledger database with made-up records.

For screenshots and manual testing on a debug build only. Every name and
amount here is invented; nothing is read from `data/`.

    python scripts/demo_data.py path/to/movements.db [YYYY-MM-DD]

The database must have been created by the app and hold no records.
"""

import random
import sqlite3
import sys
import uuid
from datetime import date, datetime, timedelta, timezone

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

    def record(day, hour, value, title, name, kind):
        if day > today:
            return
        at = datetime(day.year, day.month, day.day, hour, rng.randrange(60), tzinfo=TAIPEI)
        db.execute(
            "INSERT INTO records (id, datetime, timezone, value, title,"
            " category_name, category_type, wallet_id, profile_id)"
            " VALUES (?, ?, 'Asia/Taipei', ?, ?, ?, ?, ?, ?)",
            (
                str(uuid.UUID(int=rng.getrandbits(128), version=4)),
                int(at.timestamp() * 1000),
                value, title, name, kind, wallet, profile,
            ),
        )

    for order, (name, sticker, *_) in enumerate(EXPENSES):
        category(name, sticker, EXPENSE, order)
    category("房租", "rent", EXPENSE, len(EXPENSES))
    category("薪水", "salary", INCOME, 0)
    category("獎金", "bonus", INCOME, 1)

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
    db.commit()
    print(db.execute("SELECT count(*) FROM records").fetchone()[0], "records added")


if __name__ == "__main__":
    main()
