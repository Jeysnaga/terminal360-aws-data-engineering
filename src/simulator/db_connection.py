import os
import psycopg2
from dotenv import load_dotenv
from pathlib import Path

# Load environment variables
BASE_DIR = Path(__file__).resolve().parents[2]
load_dotenv(BASE_DIR / ".env")


def get_connection():
    return psycopg2.connect(
        host=os.getenv("DB_HOST"),
        port=os.getenv("DB_PORT"),
        database=os.getenv("DB_NAME"),
        user=os.getenv("DB_USER"),
        password=os.getenv("DB_PASSWORD"),
        connect_timeout=10,
        sslmode="require"
    )


if __name__ == "__main__":
    conn = None

    try:
        conn = get_connection()

        with conn.cursor() as cursor:
            cursor.execute("""
                SELECT COUNT(*)
                FROM public.terminal360_fact_product_movements
            """)

            count = cursor.fetchone()[0]

        print("PostgreSQL connection successful!")
        print(f"Total product movements: {count}")

    except Exception as e:
        print(f"Connection failed: {e}")

    finally:
        if conn is not None:
            conn.close()