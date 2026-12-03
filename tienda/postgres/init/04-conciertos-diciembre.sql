-- ─────────────────────────────────────────────────────────────────────
-- Migración 002 · Cinco conciertos nuevos (diciembre de 2026)
--
-- Sigue habiendo una sola base (boletera). Este archivo se aplicó a mano UNA
-- vez a esa base, sin reinicializarla:
--   kubectl -n tienda exec -i postgres-0 -- psql -U postgres -d boletera \
--     -v ON_ERROR_STOP=1 < tienda/postgres/init/04-conciertos-diciembre.sql
-- Está en init/ para que, si algún día la base se crea desde cero (al rehacer
-- el clúster o borrar su volumen), PostgreSQL lo ejecute solo después de
-- 02-datos.sql y queden otra vez los 27 conciertos.
-- Es idempotente: un concierto que ya existe (mismo artista y fecha) no se
-- vuelve a crear, así que correrla otra vez no cambia nada.
--
-- Datos de ejemplo, como 02-datos.sql: artistas, fechas y recintos reales
-- (de la cartelera del equipo); precios y ventas inventados. Aforos:
-- Palacio de los Deportes 20,000 (igual que en 02-datos.sql); Arena GNP
-- Seguros de Acapulco 10,000 (aforo aprox.: las fuentes van de 10,000 a
-- 12,143); La Maraka 1,700 (aforo aprox.).
-- ─────────────────────────────────────────────────────────────────────
BEGIN;

CREATE TEMP TABLE nuevos ON COMMIT DROP AS
WITH datos (nombre, artista, genero, descripcion, recinto, ciudad, fecha, precio_base, capacidad, porcentaje) AS (
    VALUES
    ('Emmanuel & Mijares en concierto', 'Emmanuel & Mijares', 'Balada',
     'Dos voces de la balada en una sola noche.', 'Arena GNP Seguros', 'Acapulco de Juárez',
     '2026-12-29 21:00-06'::timestamptz, 1400.00, 10000, 55),
    ('Gorillaz en concierto', 'Gorillaz', 'Rock alternativo',
     'Primera de dos fechas en el Palacio de los Deportes.', 'Palacio de los Deportes', 'Ciudad de México',
     '2026-12-09 20:00-06'::timestamptz, 1800.00, 20000, 88),
    ('Gorillaz en concierto', 'Gorillaz', 'Rock alternativo',
     'Segunda fecha en el Palacio de los Deportes.', 'Palacio de los Deportes', 'Ciudad de México',
     '2026-12-11 20:00-06'::timestamptz, 1800.00, 20000, 60),
    ('Noche de salsa', 'Adolescentes Orquesta y Tony Vega', 'Salsa',
     'Salsa para bailar toda la noche en el Palacio de la Salsa.', 'La Maraka', 'Ciudad de México',
     '2026-12-08 21:30-06'::timestamptz, 750.00, 1700, 70),
    ('Noche de salsa', 'Adolescentes Orquesta y Tony Vega', 'Salsa',
     'Segunda noche de salsa en La Maraka.', 'La Maraka', 'Ciudad de México',
     '2026-12-09 21:30-06'::timestamptz, 750.00, 1700, 40)
),
insertados AS (
    INSERT INTO eventos (nombre, artista, genero, descripcion, recinto, ciudad, fecha, precio_base, capacidad)
    SELECT d.nombre, d.artista, d.genero, d.descripcion, d.recinto, d.ciudad, d.fecha, d.precio_base, d.capacidad
    FROM datos d
    WHERE NOT EXISTS (SELECT 1 FROM eventos e WHERE e.artista = d.artista AND e.fecha = d.fecha)
    ORDER BY d.fecha
    RETURNING id, artista, fecha
)
SELECT i.id, d.porcentaje
FROM insertados i
JOIN datos d ON d.artista = i.artista AND d.fecha = i.fecha;

-- Asientos: misma regla que 02-datos.sql (filas de 50; 5 % VIP × 2.0,
-- 25 % Preferente × 1.5, 70 % General × 1.0; los primeros, los mejores)
INSERT INTO asientos (evento_id, seccion, fila, numero, precio)
SELECT e.id,
       s.seccion,
       ((n - 1) / 50 + 1)::text,
       ((n - 1) % 50) + 1,
       e.precio_base * s.factor
FROM eventos e
JOIN nuevos x ON x.id = e.id
CROSS JOIN LATERAL generate_series(1, e.capacidad) AS n
CROSS JOIN LATERAL (
    SELECT CASE WHEN n <= e.capacidad * 0.05 THEN 'VIP'
                WHEN n <= e.capacidad * 0.30 THEN 'Preferente'
                ELSE 'General' END AS seccion,
           CASE WHEN n <= e.capacidad * 0.05 THEN 2.0
                WHEN n <= e.capacidad * 0.30 THEN 1.5
                ELSE 1.0 END AS factor
) AS s
ORDER BY e.id, n;

-- Venta inicial: en cada sección, los primeros lugares hasta el porcentaje
-- del concierto, en órdenes de 2 boletos (igual que 02-datos.sql)
CREATE TEMP TABLE vendidos_nuevos ON COMMIT DROP AS
SELECT id, evento_id, row_number() OVER (PARTITION BY evento_id ORDER BY id) AS s
FROM (
    SELECT a.id,
           a.evento_id,
           row_number() OVER (PARTITION BY a.evento_id, a.seccion ORDER BY a.id) AS lugar,
           count(*)     OVER (PARTITION BY a.evento_id, a.seccion)                AS lugares,
           x.porcentaje
    FROM asientos a
    JOIN nuevos x ON x.id = a.evento_id
) v
WHERE lugar <= floor(lugares * porcentaje / 100 / 2) * 2;

INSERT INTO ordenes (evento_id, cliente_nombre, cliente_email, cantidad, total, creada_en)
SELECT e.evento_id,
       'Cliente de prueba ' || g,
       'cliente' || e.evento_id || '-' || g || '@ejemplo.com',
       2,
       0,
       now() - g * interval '1 minute'
FROM (SELECT evento_id, count(*) / 2 AS ordenes FROM vendidos_nuevos GROUP BY evento_id) e
CROSS JOIN LATERAL generate_series(1, e.ordenes::int) AS g;

WITH o AS (
    SELECT id, evento_id, row_number() OVER (PARTITION BY evento_id ORDER BY id) AS n
    FROM ordenes
    WHERE evento_id IN (SELECT id FROM nuevos)
)
UPDATE asientos a
SET estado = 'vendido',
    orden_id = o.id
FROM vendidos_nuevos v
JOIN o ON o.evento_id = v.evento_id AND o.n = (v.s + 1) / 2
WHERE a.id = v.id;

UPDATE ordenes o
SET total = t.total
FROM (SELECT orden_id, sum(precio) AS total
      FROM asientos
      WHERE evento_id IN (SELECT id FROM nuevos) AND orden_id IS NOT NULL
      GROUP BY orden_id) AS t
WHERE t.orden_id = o.id;

INSERT INTO esquema_version (version, descripcion)
VALUES ('002', 'Cinco conciertos nuevos de diciembre de 2026: Emmanuel & Mijares, Gorillaz (2) y Adolescentes Orquesta y Tony Vega (2)')
ON CONFLICT (version) DO NOTHING;

COMMIT;

ANALYZE eventos;
ANALYZE asientos;
