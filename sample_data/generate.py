import csv
import random
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).parent
CITIES = ["Moscow", "Saint Petersburg", "Kazan", "Novosibirsk", "Yekaterinburg", "Nizhny Novgorod", "Samara"]
FIRST = ["Anna", "Ivan", "Maria", "Pavel", "Olga", "Dmitry", "Elena", "Sergey", "Irina", "Alexey"]
LAST = ["Smirnov", "Ivanov", "Kuznetsov", "Popov", "Sokolov", "Lebedev", "Kozlov", "Novikov"]
CUSTOMER_FIELDS = ["customer_id", "full_name", "city", "updated_at"]
ORDER_FIELDS = ["order_id", "customer_id", "order_ts", "amount", "status", "updated_at"]

rng = random.Random(42)


def ts(day, hour=None):
    base = datetime.fromisoformat(day)
    return (base + timedelta(hours=hour if hour is not None else rng.randint(8, 22), minutes=rng.randint(0, 59))).isoformat(sep=" ")


def customer(cid, day, city=None):
    return {
        "customer_id": cid,
        "full_name": f"{rng.choice(FIRST)} {rng.choice(LAST)}",
        "city": city or rng.choice(CITIES),
        "updated_at": ts(day, 7),
    }


def order(oid, cid, order_day, load_day, status=None):
    order_ts = ts(order_day)
    return {
        "order_id": oid,
        "customer_id": cid,
        "order_ts": order_ts,
        "amount": f"{rng.uniform(300, 15000):.2f}",
        "status": status or rng.choice(["created", "paid"]),
        "updated_at": order_ts if order_day == load_day else ts(load_day),
    }


def write(folder, customers, orders):
    folder.mkdir(parents=True, exist_ok=True)
    for name, fields, rows in [("customers.csv", CUSTOMER_FIELDS, customers), ("orders.csv", ORDER_FIELDS, orders)]:
        with open(folder / name, "w", newline="") as f:
            writer = csv.DictWriter(f, fieldnames=fields)
            writer.writeheader()
            writer.writerows(rows)


def main():
    d1, d2, d3 = "2026-12-01", "2026-12-02", "2026-12-03"
    names = {}
    cities = {}

    c1 = [customer(cid, d1) for cid in range(1, 41)]
    names.update({c["customer_id"]: c["full_name"] for c in c1})
    cities.update({c["customer_id"]: c["city"] for c in c1})
    o1 = [order(oid, rng.randint(1, 40), d1, d1) for oid in range(1, 201)]
    write(ROOT / f"batch_{d1}", c1, o1)

    c2 = [customer(cid, d2) for cid in range(41, 51)]
    names.update({c["customer_id"]: c["full_name"] for c in c2})
    for cid, city in [(5, "Kazan"), (12, "Saint Petersburg"), (27, "Moscow")]:
        c2.append({**customer(cid, d2, city), "full_name": names[cid]})
    o2 = [order(oid, rng.randint(1, 50), d2, d2) for oid in range(201, 401)]
    for prev in rng.sample(o1, 20):
        o2.append({**prev, "status": rng.choice(["paid", "cancelled"]), "updated_at": ts(d2)})
    write(ROOT / f"batch_{d2}", c2, o2)

    c3 = [{**customer(cid, d3, city), "full_name": names[cid]} for cid, city in [(5, "Novosibirsk"), (33, cities[33])]]
    o3 = [order(oid, rng.randint(1, 50), d3, d3) for oid in range(401, 551)]
    o3 += [order(oid, rng.randint(1, 50), d1, d3) for oid in range(551, 556)]
    write(ROOT / f"batch_{d3}", c3, o3)

    bad = [order(oid, rng.randint(1, 50), "2026-12-04", "2026-12-04") for oid in range(556, 566)]
    bad[1]["order_id"] = bad[0]["order_id"]
    bad[2]["customer_id"] = ""
    bad[3]["amount"] = "-150.00"
    bad[4]["status"] = "lost"
    write(ROOT / "bad" / "batch_2026-12-04", [], bad)


if __name__ == "__main__":
    main()
