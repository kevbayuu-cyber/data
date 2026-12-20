-- Template: __N__ dan __MEMBER__ diganti oleh jalankan-endpoint.ps1
INSERT INTO orders (id, member_id, member_name, store_id, store_name, delivery_address, items, subtotal, delivery_fee, total_amount, payment_method, payment_status, order_status, created_at)
SELECT 'SEED'||g,
       CASE WHEN g <= 300 THEN '__MEMBER__' ELSE 'm'||(g % 2000) END,
       'Seed',
       CASE WHEN g % 2 = 0 THEN 'store_joara' ELSE 's'||(g % 20) END,
       'Toko Seed', 'Jl. Seed No. '||g,
       '[{"menuId":"m1","menuName":"Mie Pedas Level 1","price":15000,"quantity":1},{"menuId":"m2","menuName":"Es Teh","price":5000,"quantity":2}]'::jsonb,
       25000, 6206, 31206, 'qris', 'pending', 'pending',
       now() - (g || ' seconds')::interval
FROM generate_series(1, __N__) g;
ANALYZE orders;
