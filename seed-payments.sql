-- Template: __N__ dan __MEMBER__ diganti oleh jalankan-endpoint.ps1
INSERT INTO payments (id, order_id, provider, provider_order_id, gross_amount, qr_string, status, expires_at, created_at)
SELECT 'seed-'||g, 'SEED'||g, 'mock', 'SEED'||g||'-1', 31206,
       '00020101021226SEEDQR'||lpad(g::text, 10, '0'),
       CASE g % 3 WHEN 0 THEN 'paid' WHEN 1 THEN 'expired' ELSE 'pending' END,
       now() - interval '1 hour', now() - (g || ' seconds')::interval
FROM generate_series(1, __N__) g;
ANALYZE payments;
