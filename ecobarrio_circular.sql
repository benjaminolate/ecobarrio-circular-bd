-- =====================================================================
-- EcoBarrio Circular - Red Comunitaria de Reciclaje y Valorización
-- Examen final Base de Datos (ICID2241) - Universidad Gabriela Mistral
-- Autores: Benjamin Olate y Cristóbal González - Docente: Sebastián Cabezas - 6.º semestre
-- Motor: MySQL 8.0 (probado también en MariaDB 10.11)
--
-- Contenido del script:
--   1. DDL: creación de la base, 14 tablas normalizadas (3FN) e índices
--   2. Triggers y procedimientos de apoyo
--   3. DML: datos de ejemplo
--
-- El script es idempotente: elimina y vuelve a crear la base completa.
-- =====================================================================

DROP DATABASE IF EXISTS ecobarrio_circular;
CREATE DATABASE ecobarrio_circular
    CHARACTER SET utf8mb4
    COLLATE utf8mb4_unicode_ci;
USE ecobarrio_circular;
SET NAMES utf8mb4;

-- =====================================================================
-- 1. DDL - TABLAS
-- Orden de creación según dependencias: primero catálogos, luego
-- entidades principales y al final las tablas de movimiento.
-- =====================================================================

-- Catálogo de comunas de la Región Metropolitana.
CREATE TABLE comuna (
    id_comuna  INT          NOT NULL AUTO_INCREMENT,
    nombre     VARCHAR(60)  NOT NULL,
    CONSTRAINT comuna_pk PRIMARY KEY (id_comuna),
    CONSTRAINT comuna_nombre_uk UNIQUE (nombre)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Niveles de la red: 1 = Sede Central, 2 = Centro Zonal, 3 = Punto Limpio Barrial.
CREATE TABLE tipo_punto (
    id_tipo_punto  INT          NOT NULL AUTO_INCREMENT,
    nombre         VARCHAR(40)  NOT NULL,
    nivel          SMALLINT     NOT NULL,
    CONSTRAINT tipo_punto_pk PRIMARY KEY (id_tipo_punto),
    CONSTRAINT tipo_punto_nombre_uk UNIQUE (nombre),
    CONSTRAINT tipo_punto_nivel_uk UNIQUE (nivel),
    CONSTRAINT ck_tipo_punto_nivel CHECK (nivel BETWEEN 1 AND 3)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Red jerárquica de acopio. id_punto_padre apunta a la misma tabla
-- (relación recursiva): punto limpio -> centro zonal -> sede central.
CREATE TABLE punto_acopio (
    id_punto        INT           NOT NULL AUTO_INCREMENT,
    nombre          VARCHAR(100)  NOT NULL,
    id_tipo_punto   INT           NOT NULL,
    id_punto_padre  INT           NULL,
    direccion       VARCHAR(150)  NOT NULL,
    id_comuna       INT           NOT NULL,
    activo          TINYINT       NOT NULL DEFAULT 1,
    CONSTRAINT punto_acopio_pk PRIMARY KEY (id_punto),
    CONSTRAINT punto_acopio_nombre_uk UNIQUE (nombre),
    CONSTRAINT punto_acopio_tipo_fk FOREIGN KEY (id_tipo_punto)
        REFERENCES tipo_punto (id_tipo_punto),
    CONSTRAINT punto_acopio_padre_fk FOREIGN KEY (id_punto_padre)
        REFERENCES punto_acopio (id_punto),
    CONSTRAINT punto_acopio_comuna_fk FOREIGN KEY (id_comuna)
        REFERENCES comuna (id_comuna),
    CONSTRAINT ck_punto_acopio_activo CHECK (activo IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Vecinos, comercios y juntas de vecinos inscritos.
-- puntos_verdes es el saldo acumulado que mantiene el trigger de entregas.
CREATE TABLE socio (
    id_socio           INT            NOT NULL AUTO_INCREMENT,
    rut                VARCHAR(12)    NOT NULL,
    tipo_socio         VARCHAR(20)    NOT NULL,
    nombre             VARCHAR(120)   NOT NULL,
    telefono           VARCHAR(15)    NULL,
    correo             VARCHAR(100)   NULL,
    direccion          VARCHAR(150)   NOT NULL,
    id_comuna          INT            NOT NULL,
    fecha_inscripcion  DATE           NOT NULL,
    puntos_verdes      DECIMAL(10,2)  NOT NULL DEFAULT 0,
    activo             TINYINT        NOT NULL DEFAULT 1,
    CONSTRAINT socio_pk PRIMARY KEY (id_socio),
    CONSTRAINT socio_rut_uk UNIQUE (rut),
    CONSTRAINT socio_comuna_fk FOREIGN KEY (id_comuna)
        REFERENCES comuna (id_comuna),
    CONSTRAINT ck_socio_tipo CHECK (tipo_socio IN ('VECINO', 'COMERCIO', 'JUNTA_VECINOS')),
    CONSTRAINT ck_socio_puntos CHECK (puntos_verdes >= 0),
    CONSTRAINT ck_socio_activo CHECK (activo IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Monitores de terreno: cada uno está asignado a un punto limpio.
CREATE TABLE monitor (
    id_monitor  INT           NOT NULL AUTO_INCREMENT,
    rut         VARCHAR(12)   NOT NULL,
    nombre      VARCHAR(120)  NOT NULL,
    telefono    VARCHAR(15)   NULL,
    id_punto    INT           NOT NULL,
    activo      TINYINT       NOT NULL DEFAULT 1,
    CONSTRAINT monitor_pk PRIMARY KEY (id_monitor),
    CONSTRAINT monitor_rut_uk UNIQUE (rut),
    CONSTRAINT monitor_punto_fk FOREIGN KEY (id_punto)
        REFERENCES punto_acopio (id_punto),
    CONSTRAINT ck_monitor_activo CHECK (activo IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Categorías de residuos: plásticos, vidrios, metales, cartones y electrónicos.
CREATE TABLE categoria_material (
    id_categoria  INT          NOT NULL AUTO_INCREMENT,
    nombre        VARCHAR(40)  NOT NULL,
    CONSTRAINT categoria_material_pk PRIMARY KEY (id_categoria),
    CONSTRAINT categoria_material_nombre_uk UNIQUE (nombre)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Catálogo de materiales. ficha_tecnica (JSON) guarda las condiciones de
-- recepción, que cambian según el tipo de residuo.
CREATE TABLE material (
    id_material    INT            NOT NULL AUTO_INCREMENT,
    id_categoria   INT            NOT NULL,
    nombre         VARCHAR(80)    NOT NULL,
    puntos_por_kg  DECIMAL(6,2)   NOT NULL,
    precio_ref_kg  DECIMAL(10,2)  NOT NULL,
    ficha_tecnica  JSON           NULL,
    activo         TINYINT        NOT NULL DEFAULT 1,
    CONSTRAINT material_pk PRIMARY KEY (id_material),
    CONSTRAINT material_nombre_uk UNIQUE (nombre),
    CONSTRAINT material_categoria_fk FOREIGN KEY (id_categoria)
        REFERENCES categoria_material (id_categoria),
    CONSTRAINT ck_material_valores CHECK (puntos_por_kg >= 0 AND precio_ref_kg >= 0),
    CONSTRAINT ck_material_activo CHECK (activo IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Campañas ordinarias o de emergencia (contingencia VCM).
-- multiplicador_puntos premia la participación en una campaña.
CREATE TABLE campania (
    id_campania           INT           NOT NULL AUTO_INCREMENT,
    nombre                VARCHAR(100)  NOT NULL,
    tipo_campania         VARCHAR(20)   NOT NULL,
    fecha_inicio          DATE          NOT NULL,
    fecha_fin             DATE          NULL,
    multiplicador_puntos  DECIMAL(3,2)  NOT NULL DEFAULT 1.00,
    descripcion           VARCHAR(300)  NULL,
    CONSTRAINT campania_pk PRIMARY KEY (id_campania),
    CONSTRAINT campania_nombre_uk UNIQUE (nombre),
    CONSTRAINT ck_campania_tipo CHECK (tipo_campania IN ('ORDINARIA', 'EMERGENCIA')),
    CONSTRAINT ck_campania_fechas CHECK (fecha_fin IS NULL OR fecha_fin >= fecha_inicio),
    CONSTRAINT ck_campania_multiplicador CHECK (multiplicador_puntos BETWEEN 1.00 AND 3.00)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Cabecera de cada entrega de residuos que registra un monitor.
CREATE TABLE entrega (
    id_entrega     INT           NOT NULL AUTO_INCREMENT,
    id_socio       INT           NOT NULL,
    id_punto       INT           NOT NULL,
    id_monitor     INT           NOT NULL,
    id_campania    INT           NULL,
    fecha_entrega  DATE          NOT NULL,
    observacion    VARCHAR(200)  NULL,
    CONSTRAINT entrega_pk PRIMARY KEY (id_entrega),
    CONSTRAINT entrega_socio_fk FOREIGN KEY (id_socio)
        REFERENCES socio (id_socio),
    CONSTRAINT entrega_punto_fk FOREIGN KEY (id_punto)
        REFERENCES punto_acopio (id_punto),
    CONSTRAINT entrega_monitor_fk FOREIGN KEY (id_monitor)
        REFERENCES monitor (id_monitor),
    CONSTRAINT entrega_campania_fk FOREIGN KEY (id_campania)
        REFERENCES campania (id_campania)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Detalle de la entrega: un material por fila con su peso en kilogramos.
-- puntos_otorgados lo calcula el trigger con el puntaje vigente.
CREATE TABLE detalle_entrega (
    id_detalle        INT            NOT NULL AUTO_INCREMENT,
    id_entrega        INT            NOT NULL,
    id_material       INT            NOT NULL,
    peso_kg           DECIMAL(8,2)   NOT NULL,
    puntos_otorgados  DECIMAL(10,2)  NOT NULL DEFAULT 0,
    CONSTRAINT detalle_entrega_pk PRIMARY KEY (id_detalle),
    CONSTRAINT detalle_entrega_uk UNIQUE (id_entrega, id_material),
    CONSTRAINT detalle_entrega_entrega_fk FOREIGN KEY (id_entrega)
        REFERENCES entrega (id_entrega),
    CONSTRAINT detalle_entrega_material_fk FOREIGN KEY (id_material)
        REFERENCES material (id_material),
    CONSTRAINT ck_detalle_entrega_peso CHECK (peso_kg > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Auditoría: entregas que superan 50 kg (posible acopio comercial no declarado).
CREATE TABLE alerta_entrega (
    id_alerta      INT           NOT NULL AUTO_INCREMENT,
    id_entrega     INT           NOT NULL,
    peso_total_kg  DECIMAL(8,2)  NOT NULL,
    fecha_alerta   DATETIME      NOT NULL,
    motivo         VARCHAR(200)  NOT NULL,
    estado         VARCHAR(20)   NOT NULL DEFAULT 'PENDIENTE',
    CONSTRAINT alerta_entrega_pk PRIMARY KEY (id_alerta),
    CONSTRAINT alerta_entrega_uk UNIQUE (id_entrega),
    CONSTRAINT alerta_entrega_entrega_fk FOREIGN KEY (id_entrega)
        REFERENCES entrega (id_entrega),
    CONSTRAINT ck_alerta_estado CHECK (estado IN ('PENDIENTE', 'REVISADA', 'DESCARTADA'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Plantas recicladoras industriales que compran el material compactado.
CREATE TABLE planta_recicladora (
    id_planta     INT           NOT NULL AUTO_INCREMENT,
    rut           VARCHAR(12)   NOT NULL,
    razon_social  VARCHAR(120)  NOT NULL,
    direccion     VARCHAR(150)  NOT NULL,
    id_comuna     INT           NOT NULL,
    telefono      VARCHAR(15)   NULL,
    CONSTRAINT planta_recicladora_pk PRIMARY KEY (id_planta),
    CONSTRAINT planta_recicladora_rut_uk UNIQUE (rut),
    CONSTRAINT planta_recicladora_comuna_fk FOREIGN KEY (id_comuna)
        REFERENCES comuna (id_comuna)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Orden de despacho desde la sede central hacia una planta.
-- monto_total lo mantiene el trigger de detalle_despacho.
CREATE TABLE orden_despacho (
    id_orden         INT            NOT NULL AUTO_INCREMENT,
    id_planta        INT            NOT NULL,
    id_punto_origen  INT            NOT NULL,
    fecha_emision    DATE           NOT NULL,
    fecha_retiro     DATE           NULL,
    monto_total      DECIMAL(12,2)  NOT NULL DEFAULT 0,
    estado           VARCHAR(20)    NOT NULL DEFAULT 'PENDIENTE',
    CONSTRAINT orden_despacho_pk PRIMARY KEY (id_orden),
    CONSTRAINT orden_despacho_planta_fk FOREIGN KEY (id_planta)
        REFERENCES planta_recicladora (id_planta),
    CONSTRAINT orden_despacho_punto_fk FOREIGN KEY (id_punto_origen)
        REFERENCES punto_acopio (id_punto),
    CONSTRAINT ck_orden_estado CHECK (estado IN ('PENDIENTE', 'RETIRADA', 'ANULADA')),
    CONSTRAINT ck_orden_fechas CHECK (fecha_retiro IS NULL OR fecha_retiro >= fecha_emision)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- Detalle de kilos vendidos por material y precio pactado en la orden.
CREATE TABLE detalle_despacho (
    id_orden     INT            NOT NULL,
    id_material  INT            NOT NULL,
    kilos        DECIMAL(10,2)  NOT NULL,
    precio_kg    DECIMAL(10,2)  NOT NULL,
    CONSTRAINT detalle_despacho_pk PRIMARY KEY (id_orden, id_material),
    CONSTRAINT detalle_despacho_orden_fk FOREIGN KEY (id_orden)
        REFERENCES orden_despacho (id_orden),
    CONSTRAINT detalle_despacho_material_fk FOREIGN KEY (id_material)
        REFERENCES material (id_material),
    CONSTRAINT ck_detalle_despacho_valores CHECK (kilos > 0 AND precio_kg >= 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ---------------------------------------------------------------------
-- 1.1 ÍNDICES SECUNDARIOS (optimización)
-- InnoDB ya indexa las claves primarias, las UNIQUE y las claves foráneas.
-- Estos índices apoyan los filtros más frecuentes de los informes:
--   idx_entrega_fecha       -> consultas por período (C3, C6)
--   idx_entrega_punto_fecha -> actividad de cada punto en un período (C4)
--   idx_alerta_estado       -> revisión de alertas pendientes (C13)
-- ---------------------------------------------------------------------
CREATE INDEX idx_entrega_fecha       ON entrega (fecha_entrega);
CREATE INDEX idx_entrega_punto_fecha ON entrega (id_punto, fecha_entrega);
CREATE INDEX idx_alerta_estado       ON alerta_entrega (estado);

-- =====================================================================
-- 2. TRIGGERS Y PROCEDIMIENTOS DE APOYO
-- Escritos en el SQL procedural de MySQL (equivalente funcional a PL/SQL
-- de Oracle). Los errores de negocio se informan con SIGNAL SQLSTATE '45000'.
-- =====================================================================

DELIMITER $$

-- ---------------------------------------------------------------------
-- 2.1 Jerarquía de la red de acopio
-- Una sede central no tiene superior; un centro zonal debe depender de
-- la sede central y un punto limpio de un centro zonal.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_validar_jerarquia(
    IN p_id_punto       INT,
    IN p_id_tipo_punto  INT,
    IN p_id_punto_padre INT)
BEGIN
    DECLARE v_nivel        SMALLINT DEFAULT NULL;
    DECLARE v_nivel_padre  SMALLINT DEFAULT NULL;

    SELECT nivel INTO v_nivel
    FROM tipo_punto WHERE id_tipo_punto = p_id_tipo_punto;

    IF v_nivel = 1 THEN
        IF p_id_punto_padre IS NOT NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'La sede central no puede depender de otro punto';
        END IF;
    ELSE
        IF p_id_punto_padre IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Todo centro zonal o punto limpio debe reportar a un centro superior';
        END IF;
        IF p_id_punto_padre = p_id_punto THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Un punto no puede depender de sí mismo';
        END IF;
        SELECT t.nivel INTO v_nivel_padre
        FROM punto_acopio p
        JOIN tipo_punto t ON t.id_tipo_punto = p.id_tipo_punto
        WHERE p.id_punto = p_id_punto_padre;
        IF v_nivel_padre IS NULL OR v_nivel_padre <> v_nivel - 1 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'El punto superior no corresponde al nivel jerárquico inmediatamente anterior';
        END IF;
    END IF;
END$$

CREATE TRIGGER trg_punto_acopio_bi
BEFORE INSERT ON punto_acopio
FOR EACH ROW
BEGIN
    CALL sp_validar_jerarquia(NULL, NEW.id_tipo_punto, NEW.id_punto_padre);
END$$

CREATE TRIGGER trg_punto_acopio_bu
BEFORE UPDATE ON punto_acopio
FOR EACH ROW
BEGIN
    CALL sp_validar_jerarquia(NEW.id_punto, NEW.id_tipo_punto, NEW.id_punto_padre);
END$$

-- ---------------------------------------------------------------------
-- 2.2 Validación de la entrega
-- Se recibe solo en un punto limpio activo, la registra el monitor
-- asignado a ese punto, el socio debe estar activo y, si la entrega
-- pertenece a una campaña, la fecha debe estar dentro de su vigencia.
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_entrega_bi
BEFORE INSERT ON entrega
FOR EACH ROW
BEGIN
    DECLARE v_nivel          SMALLINT DEFAULT NULL;
    DECLARE v_punto_activo   TINYINT  DEFAULT NULL;
    DECLARE v_punto_monitor  INT      DEFAULT NULL;
    DECLARE v_monitor_activo TINYINT  DEFAULT NULL;
    DECLARE v_socio_activo   TINYINT  DEFAULT NULL;
    DECLARE v_inicio         DATE     DEFAULT NULL;
    DECLARE v_fin            DATE     DEFAULT NULL;

    SELECT t.nivel, p.activo INTO v_nivel, v_punto_activo
    FROM punto_acopio p
    JOIN tipo_punto t ON t.id_tipo_punto = p.id_tipo_punto
    WHERE p.id_punto = NEW.id_punto;
    IF v_nivel IS NULL OR v_nivel <> 3 OR v_punto_activo <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Las entregas se reciben solo en puntos limpios activos';
    END IF;

    SELECT id_punto, activo INTO v_punto_monitor, v_monitor_activo
    FROM monitor WHERE id_monitor = NEW.id_monitor;
    IF v_monitor_activo IS NULL OR v_monitor_activo <> 1 OR v_punto_monitor <> NEW.id_punto THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El monitor debe estar activo y asignado al punto limpio de la entrega';
    END IF;

    SELECT activo INTO v_socio_activo FROM socio WHERE id_socio = NEW.id_socio;
    IF v_socio_activo IS NULL OR v_socio_activo <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El socio no existe o está inactivo';
    END IF;

    IF NEW.id_campania IS NOT NULL THEN
        SELECT fecha_inicio, fecha_fin INTO v_inicio, v_fin
        FROM campania WHERE id_campania = NEW.id_campania;
        IF NEW.fecha_entrega < v_inicio
           OR (v_fin IS NOT NULL AND NEW.fecha_entrega > v_fin) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'La fecha de la entrega está fuera de la vigencia de la campaña';
        END IF;
    END IF;
END$$

-- ---------------------------------------------------------------------
-- 2.3 TRIGGER PRINCIPAL: Puntos Verdes y alerta de 50 kg
-- (a) Antes de insertar: calcula los puntos con el puntaje vigente del
--     material y el multiplicador de la campaña, si corresponde.
-- (b) Después de insertar: suma los puntos al saldo del socio y, si el
--     total de la entrega supera 50 kg, registra una alerta de auditoría.
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_detalle_entrega_bi
BEFORE INSERT ON detalle_entrega
FOR EACH ROW
BEGIN
    DECLARE v_puntos_kg      DECIMAL(6,2) DEFAULT NULL;
    DECLARE v_activo         TINYINT      DEFAULT NULL;
    DECLARE v_multiplicador  DECIMAL(3,2) DEFAULT 1.00;

    SELECT puntos_por_kg, activo INTO v_puntos_kg, v_activo
    FROM material WHERE id_material = NEW.id_material;
    IF v_activo IS NULL OR v_activo <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'El material no existe o no se está recibiendo';
    END IF;

    SELECT COALESCE(c.multiplicador_puntos, 1.00) INTO v_multiplicador
    FROM entrega e
    LEFT JOIN campania c ON c.id_campania = e.id_campania
    WHERE e.id_entrega = NEW.id_entrega;

    SET NEW.puntos_otorgados = ROUND(NEW.peso_kg * v_puntos_kg * v_multiplicador, 2);
END$$

CREATE TRIGGER trg_detalle_entrega_ai
AFTER INSERT ON detalle_entrega
FOR EACH ROW
BEGIN
    DECLARE v_total_kg DECIMAL(8,2) DEFAULT 0;

    -- Actualiza el saldo de Puntos Verdes del socio de la entrega
    UPDATE socio s
    JOIN entrega e ON e.id_socio = s.id_socio
    SET s.puntos_verdes = s.puntos_verdes + NEW.puntos_otorgados
    WHERE e.id_entrega = NEW.id_entrega;

    -- Auditoría: total acumulado de la entrega
    SELECT SUM(peso_kg) INTO v_total_kg
    FROM detalle_entrega WHERE id_entrega = NEW.id_entrega;

    IF v_total_kg > 50 THEN
        IF EXISTS (SELECT 1 FROM alerta_entrega WHERE id_entrega = NEW.id_entrega) THEN
            UPDATE alerta_entrega
            SET peso_total_kg = v_total_kg,
                motivo = CONCAT('Entrega de ', v_total_kg,
                                ' kg supera el umbral de 50 kg: posible acopio comercial no declarado')
            WHERE id_entrega = NEW.id_entrega;
        ELSE
            INSERT INTO alerta_entrega (id_entrega, peso_total_kg, fecha_alerta, motivo, estado)
            VALUES (NEW.id_entrega, v_total_kg, NOW(),
                    CONCAT('Entrega de ', v_total_kg,
                           ' kg supera el umbral de 50 kg: posible acopio comercial no declarado'),
                    'PENDIENTE');
        END IF;
    END IF;
END$$

-- Trazabilidad: un detalle registrado no se modifica ni se elimina,
-- porque ya generó puntos y forma parte del historial auditable.
CREATE TRIGGER trg_detalle_entrega_bu
BEFORE UPDATE ON detalle_entrega
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El detalle de una entrega no se modifica: registre una entrega de corrección';
END$$

CREATE TRIGGER trg_detalle_entrega_bd
BEFORE DELETE ON detalle_entrega
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'El detalle de una entrega no se elimina: forma parte del historial auditable';
END$$

-- ---------------------------------------------------------------------
-- 2.4 Ventas: origen en la sede central y monto total de la orden
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_orden_despacho_bi
BEFORE INSERT ON orden_despacho
FOR EACH ROW
BEGIN
    DECLARE v_nivel SMALLINT DEFAULT NULL;
    SELECT t.nivel INTO v_nivel
    FROM punto_acopio p
    JOIN tipo_punto t ON t.id_tipo_punto = p.id_tipo_punto
    WHERE p.id_punto = NEW.id_punto_origen;
    IF v_nivel IS NULL OR v_nivel <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Las órdenes de despacho se emiten solo desde la sede central';
    END IF;
END$$

CREATE PROCEDURE sp_recalcular_monto_orden(IN p_id_orden INT)
BEGIN
    UPDATE orden_despacho
    SET monto_total = (SELECT COALESCE(SUM(kilos * precio_kg), 0)
                       FROM detalle_despacho
                       WHERE id_orden = p_id_orden)
    WHERE id_orden = p_id_orden;
END$$

CREATE TRIGGER trg_detalle_despacho_ai
AFTER INSERT ON detalle_despacho
FOR EACH ROW
BEGIN
    CALL sp_recalcular_monto_orden(NEW.id_orden);
END$$

CREATE TRIGGER trg_detalle_despacho_au
AFTER UPDATE ON detalle_despacho
FOR EACH ROW
BEGIN
    CALL sp_recalcular_monto_orden(NEW.id_orden);
    IF OLD.id_orden <> NEW.id_orden THEN
        CALL sp_recalcular_monto_orden(OLD.id_orden);
    END IF;
END$$

CREATE TRIGGER trg_detalle_despacho_ad
AFTER DELETE ON detalle_despacho
FOR EACH ROW
BEGIN
    CALL sp_recalcular_monto_orden(OLD.id_orden);
END$$

DELIMITER ;

-- =====================================================================
-- 3. DML - DATOS DE EJEMPLO
-- Datos ficticios pero coherentes con el caso (RUT con dígito verificador
-- válido, direcciones y comunas de la Región Metropolitana, precios de
-- referencia en pesos chilenos por kilogramo).
-- Los puntos verdes, las alertas y los montos de las órdenes NO se
-- insertan a mano: los calculan los triggers.
-- =====================================================================

INSERT INTO comuna (nombre) VALUES
    ('Quilicura'),
    ('Puente Alto'),
    ('La Florida'),
    ('Peñalolén'),
    ('Ñuñoa'),
    ('Maipú'),
    ('Santiago'),
    ('Renca'),
    ('San Bernardo'),
    ('Lampa');

INSERT INTO tipo_punto (nombre, nivel) VALUES
    ('Sede Central', 1),
    ('Centro Zonal', 2),
    ('Punto Limpio Barrial', 3);

-- La sede se inserta primero: el trigger exige que el superior ya exista.
INSERT INTO punto_acopio (id_punto, nombre, id_tipo_punto, id_punto_padre, direccion, id_comuna) VALUES
    (1, 'Planta de Clasificación EcoBarrio', 1, NULL, 'Av. Lo Echevers 1250', 1),
    (2, 'Centro Zonal Sur', 2, 1, 'Av. Concha y Toro 2140', 2),
    (3, 'Centro Zonal Oriente', 2, 1, 'Av. Grecia 7850', 4),
    (4, 'Centro Zonal Poniente', 2, 1, 'Av. Pajaritos 3320', 6),
    (5, 'Punto Limpio Villa Los Andes', 3, 2, 'Pasaje Los Aromos 455', 2),
    (6, 'Punto Limpio Plaza Bellavista', 3, 2, 'Av. Vicuña Mackenna 8910', 3),
    (7, 'Punto Limpio Lo Hermida', 3, 3, 'Calle Las Torres 1876', 4),
    (8, 'Punto Limpio Plaza Ñuñoa', 3, 3, 'Av. Irarrázaval 3410', 5),
    (9, 'Punto Limpio Villa Los Héroes', 3, 4, 'Calle Los Héroes 912', 6),
    (10, 'Punto Limpio Barrio Yungay', 3, 4, 'Calle Libertad 540', 7);

INSERT INTO socio (rut, tipo_socio, nombre, telefono, correo, direccion, id_comuna, fecha_inscripcion) VALUES
    ('16.257.219-9', 'VECINO', 'María José Contreras Soto', '+56970932756', 'm.contreras@correo.cl', 'Pasaje Los Aromos 471', 2, '2026-03-04'),
    ('16.694.438-4', 'VECINO', 'Juan Pablo Muñoz Reyes', '+56947686436', 'j.munoz@correo.cl', 'Calle El Peumo 1320', 2, '2026-03-11'),
    ('17.131.657-K', 'VECINO', 'Camila Andrea Rojas Fuentes', '+56989260313', 'c.rojas@correo.cl', 'Av. Walker Martínez 2215', 3, '2026-03-18'),
    ('17.568.876-5', 'VECINO', 'Luis Alberto Díaz Pérez', '+56999410515', 'l.diaz@correo.cl', 'Calle Las Torres 1940', 4, '2026-04-02'),
    ('18.006.095-2', 'VECINO', 'Francisca Valenzuela Tapia', '+56992358567', 'f.tapia@correo.cl', 'Calle Suecia 2875', 5, '2026-04-09'),
    ('18.443.314-1', 'VECINO', 'Diego Ignacio Herrera Silva', '+56946402279', 'd.herrera@correo.cl', 'Calle Los Héroes 1104', 6, '2026-04-15'),
    ('18.880.533-7', 'VECINO', 'Rosa Elena Morales Vega', '+56940960738', 'r.morales@correo.cl', 'Calle Esperanza 735', 7, '2026-05-06'),
    ('19.317.752-2', 'VECINO', 'Tomás Andrés Navarro Lagos', '+56982933754', 't.navarro@correo.cl', 'Av. Gabriela Poniente 655', 2, '2026-05-20'),
    ('65.979.979-0', 'JUNTA_VECINOS', 'Junta de Vecinos Villa Los Andes', '+56966431954', 'contacto.andes@correo.cl', 'Pasaje Los Aromos 401', 2, '2026-03-02'),
    ('66.077.310-K', 'JUNTA_VECINOS', 'Junta de Vecinos Lo Hermida Sector 3', '+56966191267', 'contacto.3@correo.cl', 'Calle Las Torres 1802', 4, '2026-03-25'),
    ('77.614.587-4', 'COMERCIO', 'Almacén y Botillería Don Lucho', '+56964152849', 'contacto.lucho@correo.cl', 'Av. Pajaritos 3510', 6, '2026-04-20'),
    ('77.733.004-7', 'COMERCIO', 'Minimarket La Esquina de Yungay', '+56976803968', 'contacto.yungay@correo.cl', 'Calle Libertad 612', 7, '2026-05-13'),
    ('77.851.421-4', 'COMERCIO', 'Verdulería y Frutería El Huerto', '+56997978325', 'contacto.huerto@correo.cl', 'Av. Vicuña Mackenna 9025', 3, '2026-06-01');

INSERT INTO monitor (rut, nombre, telefono, id_punto) VALUES
    ('17.204.000-4', 'Patricia Inés Cárdenas Ruiz', '+56986760552', 5),
    ('17.817.457-6', 'Héctor Manuel Soto Aravena', '+56943815564', 6),
    ('18.430.914-9', 'Valentina Paz Espinoza Cid', '+56955626113', 7),
    ('19.044.371-K', 'Sebastián Felipe Guzmán Ortiz', '+56989943000', 8),
    ('19.657.828-5', 'Javiera Belén Pizarro Núñez', '+56964069076', 9),
    ('20.271.285-1', 'Ricardo Esteban Molina Paredes', '+56946431612', 10);

INSERT INTO categoria_material (nombre) VALUES
    ('Plásticos'),
    ('Vidrios'),
    ('Metales'),
    ('Cartones y papeles'),
    ('Electrónicos menores');

INSERT INTO material (id_material, id_categoria, nombre, puntos_por_kg, precio_ref_kg, ficha_tecnica) VALUES
    (1, 1, 'Botellas PET', 10.00, 230.00, '{"polimero": "PET", "codigo_resina": 1, "nivel_limpieza": "sin restos de líquido", "retiro_etiqueta": true, "retiro_tapa": true, "compactado": "aplastado"}'),
    (2, 1, 'Plástico rígido PEAD', 8.00, 180.00, '{"polimero": "PEAD", "codigo_resina": 2, "nivel_limpieza": "enjuagado", "retiro_etiqueta": false, "ejemplos": ["bidones", "envases de detergente", "cajones"]}'),
    (3, 2, 'Vidrio de envases', 2.00, 25.00, '{"colores_aceptados": ["transparente", "verde", "ámbar"], "retiro_tapas_metalicas": true, "excluye": ["cerámica", "espejos", "ampolletas", "vidrio plano"]}'),
    (4, 3, 'Latas de aluminio', 25.00, 750.00, '{"tipo": "no ferroso", "atraido_por_iman": false, "nivel_limpieza": "enjuagado", "compactado": true}'),
    (5, 3, 'Chatarra ferrosa', 4.00, 110.00, '{"tipo": "ferroso", "atraido_por_iman": true, "peso_max_pieza_kg": 15, "excluye": ["cilindros de gas", "envases de aerosol"]}'),
    (6, 4, 'Cartón corrugado', 4.00, 70.00, '{"tipo": "corrugado", "debe_estar_seco": true, "plegado": true, "excluye": ["cartón con restos de comida", "cartón encerado"]}'),
    (7, 4, 'Papel blanco', 5.00, 110.00, '{"tipo": "papel de oficina", "debe_estar_seco": true, "excluye": ["papel plastificado", "servilletas", "papel térmico"]}'),
    (8, 5, 'Pequeños electrodomésticos', 12.00, 150.00, '{"estado_bateria": "retirada o sin hinchazón", "componentes_peligrosos": ["condensadores", "cables con cobre"], "voltaje_max": 220, "requiere_cable": true}'),
    (9, 5, 'Celulares y tablets', 30.00, 900.00, '{"estado_bateria": "incluida y sin daño visible", "componentes_peligrosos": ["batería de litio"], "voltaje_nominal": 3.7, "borrado_datos": "responsabilidad del socio"}');

INSERT INTO campania (id_campania, nombre, tipo_campania, fecha_inicio, fecha_fin, multiplicador_puntos, descripcion) VALUES
    (1, 'Operativo post temporal de junio', 'EMERGENCIA', '2026-06-22', '2026-07-12', 1.50,
        'Recolección extraordinaria de residuos tras el sistema frontal que afectó a la zona sur y oriente de Santiago'),
    (2, 'Reciclatón de Primavera', 'ORDINARIA', '2026-09-07', '2026-09-27', 1.20,
        'Campaña de incentivo en juntas de vecinos con talleres ambientales en los puntos limpios');

INSERT INTO entrega (id_entrega, id_socio, id_punto, id_monitor, id_campania, fecha_entrega, observacion) VALUES
    (1, 11, 9, 5, NULL, '2026-06-16', 'Entrega de alto volumen; el socio declara cartón de bodega'),
    (2, 12, 10, 6, NULL, '2026-06-16', 'Entrega de alto volumen; el socio declara cartón de bodega'),
    (3, 6, 9, 5, 1, '2026-06-22', NULL),
    (4, 2, 5, 1, 1, '2026-06-26', NULL),
    (5, 10, 7, 3, 1, '2026-06-30', NULL),
    (6, 10, 7, 3, 1, '2026-07-03', NULL),
    (7, 10, 7, 3, 1, '2026-07-06', NULL),
    (8, 5, 8, 4, 1, '2026-07-07', NULL),
    (9, 10, 7, 3, 1, '2026-07-07', NULL),
    (10, 11, 9, 5, 1, '2026-07-09', NULL),
    (11, 11, 9, 5, NULL, '2026-07-14', NULL),
    (12, 3, 6, 2, NULL, '2026-07-16', NULL),
    (13, 6, 9, 5, NULL, '2026-07-21', NULL),
    (14, 4, 7, 3, NULL, '2026-07-27', NULL),
    (15, 13, 6, 2, NULL, '2026-07-27', NULL),
    (16, 7, 10, 6, NULL, '2026-07-31', NULL),
    (17, 1, 5, 1, NULL, '2026-08-02', NULL),
    (18, 10, 7, 3, NULL, '2026-08-02', NULL),
    (19, 6, 9, 5, NULL, '2026-08-03', NULL),
    (20, 9, 5, 1, NULL, '2026-08-07', NULL),
    (21, 8, 5, 1, NULL, '2026-08-10', NULL),
    (22, 5, 8, 4, NULL, '2026-08-11', NULL),
    (23, 8, 5, 1, NULL, '2026-08-11', NULL),
    (24, 3, 6, 2, NULL, '2026-08-12', NULL),
    (25, 10, 7, 3, NULL, '2026-08-12', NULL),
    (26, 7, 10, 6, NULL, '2026-08-20', NULL),
    (27, 1, 5, 1, NULL, '2026-08-22', NULL),
    (28, 9, 5, 1, NULL, '2026-08-22', NULL),
    (29, 12, 10, 6, NULL, '2026-08-29', NULL),
    (30, 8, 5, 1, NULL, '2026-09-02', NULL),
    (31, 13, 6, 2, NULL, '2026-09-05', NULL),
    (32, 5, 8, 4, 2, '2026-09-08', NULL),
    (33, 4, 7, 3, 2, '2026-09-09', NULL),
    (34, 2, 5, 1, 2, '2026-09-15', NULL),
    (35, 11, 9, 5, 2, '2026-09-15', NULL),
    (36, 13, 6, 2, 2, '2026-09-17', NULL),
    (37, 9, 5, 1, 2, '2026-09-18', NULL),
    (38, 7, 10, 6, 2, '2026-09-19', NULL),
    (39, 7, 10, 6, 2, '2026-09-19', NULL),
    (40, 12, 10, 6, 2, '2026-09-23', NULL),
    (41, 12, 10, 6, 2, '2026-09-26', NULL),
    (42, 3, 6, 2, NULL, '2026-09-28', NULL),
    (43, 3, 6, 2, NULL, '2026-09-30', NULL),
    (44, 4, 7, 3, NULL, '2026-09-30', NULL),
    (45, 6, 9, 5, NULL, '2026-10-01', NULL),
    (46, 9, 5, 1, NULL, '2026-10-13', NULL),
    (47, 1, 5, 1, NULL, '2026-10-16', NULL),
    (48, 1, 5, 1, NULL, '2026-10-19', NULL),
    (49, 9, 5, 1, NULL, '2026-10-22', NULL),
    (50, 2, 5, 1, NULL, '2026-10-28', NULL),
    (51, 9, 5, 1, NULL, '2026-11-02', NULL),
    (52, 13, 6, 2, NULL, '2026-11-04', NULL),
    (53, 11, 9, 5, NULL, '2026-11-14', NULL),
    (54, 2, 5, 1, NULL, '2026-11-15', NULL),
    (55, 12, 10, 6, NULL, '2026-11-16', NULL),
    (56, 13, 6, 2, NULL, '2026-11-17', NULL),
    (57, 4, 7, 3, NULL, '2026-11-19', NULL),
    (58, 5, 8, 4, NULL, '2026-11-21', NULL),
    (59, 8, 5, 1, NULL, '2026-11-22', NULL);

-- Al insertar el detalle se ejecutan los triggers: calculan los puntos,
-- actualizan el saldo del socio y generan las alertas de más de 50 kg.
INSERT INTO detalle_entrega (id_entrega, id_material, peso_kg) VALUES
    (1, 6, 38.40),
    (1, 1, 16.75),
    (1, 3, 9.20),
    (2, 6, 31.60),
    (2, 4, 5.80),
    (2, 3, 22.30),
    (3, 8, 3.16),
    (3, 4, 1.40),
    (3, 1, 3.77),
    (4, 8, 5.55),
    (4, 9, 0.45),
    (4, 4, 1.67),
    (5, 6, 11.11),
    (5, 4, 1.72),
    (6, 5, 12.72),
    (6, 1, 10.00),
    (6, 3, 11.68),
    (7, 3, 20.17),
    (7, 4, 3.90),
    (8, 1, 3.79),
    (8, 8, 5.96),
    (8, 9, 0.69),
    (9, 1, 6.08),
    (9, 7, 4.09),
    (9, 6, 9.51),
    (10, 1, 15.66),
    (10, 3, 21.85),
    (11, 6, 23.98),
    (11, 4, 5.96),
    (12, 1, 2.43),
    (12, 9, 0.75),
    (12, 6, 1.38),
    (13, 2, 0.68),
    (13, 9, 0.49),
    (14, 2, 1.79),
    (14, 4, 1.20),
    (14, 8, 4.11),
    (15, 6, 15.10),
    (15, 1, 7.64),
    (15, 3, 14.35),
    (16, 4, 1.25),
    (16, 9, 0.64),
    (17, 3, 6.09),
    (17, 9, 0.80),
    (17, 8, 5.34),
    (18, 5, 11.26),
    (18, 3, 17.74),
    (19, 8, 5.72),
    (19, 4, 0.70),
    (19, 2, 1.98),
    (20, 3, 15.60),
    (20, 2, 3.55),
    (20, 5, 8.45),
    (21, 4, 0.92),
    (22, 3, 6.74),
    (22, 9, 0.49),
    (22, 2, 1.26),
    (23, 6, 2.02),
    (24, 2, 1.36),
    (24, 9, 0.46),
    (25, 3, 9.54),
    (25, 7, 3.92),
    (26, 7, 2.45),
    (26, 3, 7.35),
    (27, 4, 1.05),
    (27, 7, 2.89),
    (27, 6, 3.06),
    (28, 7, 4.94),
    (28, 2, 2.95),
    (28, 3, 18.48),
    (29, 1, 11.42),
    (29, 6, 21.43),
    (30, 7, 1.68),
    (30, 1, 1.41),
    (31, 3, 11.95),
    (31, 6, 18.65),
    (31, 4, 5.02),
    (32, 7, 2.05),
    (32, 1, 3.77),
    (33, 6, 1.78),
    (34, 4, 1.04),
    (35, 6, 28.56),
    (35, 4, 2.00),
    (35, 3, 17.48),
    (36, 4, 5.24),
    (36, 3, 16.67),
    (37, 6, 5.77),
    (37, 5, 7.31),
    (38, 8, 2.33),
    (38, 1, 1.32),
    (38, 2, 0.81),
    (39, 2, 1.73),
    (40, 1, 15.88),
    (40, 3, 22.86),
    (40, 4, 3.57),
    (41, 4, 5.31),
    (41, 1, 16.00),
    (42, 4, 0.78),
    (42, 9, 0.43),
    (43, 4, 1.27),
    (44, 6, 4.84),
    (44, 4, 0.77),
    (45, 3, 1.63),
    (45, 4, 0.61),
    (46, 5, 10.58),
    (46, 6, 7.93),
    (47, 1, 2.75),
    (47, 3, 5.71),
    (47, 6, 5.48),
    (48, 9, 0.61),
    (49, 1, 5.03),
    (49, 3, 9.63),
    (49, 4, 1.93),
    (50, 2, 1.65),
    (51, 4, 4.72),
    (51, 1, 8.08),
    (52, 1, 7.46),
    (52, 3, 27.12),
    (53, 3, 25.00),
    (53, 4, 3.37),
    (54, 7, 0.99),
    (55, 4, 2.20),
    (55, 6, 31.71),
    (55, 3, 14.33),
    (56, 4, 5.88),
    (56, 1, 9.57),
    (56, 3, 18.74),
    (57, 8, 3.25),
    (58, 2, 1.34),
    (59, 1, 1.52);

INSERT INTO planta_recicladora (id_planta, rut, razon_social, direccion, id_comuna, telefono) VALUES
    (1, '77.215.480-1', 'Recuperadora Metropolitana de Plásticos SpA', 'Camino Lo Boza 8420', 8, '+56228759377'),
    (2, '76.904.133-8', 'Metales Andinos Reciclaje Ltda.', 'Av. Las Industrias 1560', 9, '+56224863225'),
    (3, '77.488.902-7', 'Papelera Circular del Maipo SpA', 'Camino Noviciado 3950', 10, '+56228258547'),
    (4, '76.651.287-9', 'Vidrios Reciclados Central SpA', 'Av. Américo Vespucio 2780', 1, '+56229826706');

INSERT INTO orden_despacho (id_orden, id_planta, id_punto_origen, fecha_emision, fecha_retiro, estado) VALUES
    (1, 1, 1, '2026-08-31', '2026-09-03', 'RETIRADA'),
    (2, 2, 1, '2026-09-30', '2026-10-02', 'RETIRADA'),
    (3, 3, 1, '2026-10-30', '2026-11-03', 'RETIRADA'),
    (4, 4, 1, '2026-11-26', NULL, 'PENDIENTE');

-- monto_total de cada orden lo calcula el trigger de detalle_despacho.
INSERT INTO detalle_despacho (id_orden, id_material, kilos, precio_kg) VALUES
    (1, 1, 69.79, 225.00),
    (1, 2, 12.21, 190.00),
    (2, 4, 45.51, 744.00),
    (2, 5, 35.77, 112.00),
    (2, 8, 28.95, 146.00),
    (2, 9, 4.68, 902.00),
    (3, 6, 207.54, 74.00),
    (3, 7, 19.82, 110.00),
    (4, 3, 334.60, 25.00);

-- =====================================================================
-- 4. CONSULTAS (manual de consultas)
-- Cada consulta indica la necesidad de la cooperativa que responde.
-- =====================================================================

-- ---------------------------------------------------------------------
-- C1. CTE RECURSIVA: árbol de la red de acopio
-- Recorre la jerarquía desde la sede central hacia abajo y arma la ruta
-- completa de cada punto (sede > centro zonal > punto limpio).
-- ---------------------------------------------------------------------
WITH RECURSIVE red AS (
    SELECT p.id_punto,
           p.nombre,
           p.id_punto_padre,
           1 AS nivel,
           CAST(p.nombre AS CHAR(500)) AS ruta
    FROM punto_acopio p
    WHERE p.id_punto_padre IS NULL
    UNION ALL
    SELECT h.id_punto,
           h.nombre,
           h.id_punto_padre,
           r.nivel + 1,
           CONCAT(r.ruta, ' > ', h.nombre)
    FROM punto_acopio h
    JOIN red r ON h.id_punto_padre = r.id_punto
)
SELECT r.nivel,
       CONCAT(REPEAT('    ', r.nivel - 1), r.nombre) AS punto,
       t.nombre AS tipo,
       r.ruta
FROM red r
JOIN punto_acopio p ON p.id_punto = r.id_punto
JOIN tipo_punto t ON t.id_tipo_punto = p.id_tipo_punto
ORDER BY r.ruta;

-- ---------------------------------------------------------------------
-- C2. CTE RECURSIVA + AGREGACIÓN: flujo de material desde el barrio
-- hasta la planta. Cada nodo suma los kilos recibidos en todos los
-- puntos que dependen de él (un centro zonal acumula sus puntos limpios
-- y la sede central acumula toda la red).
-- ---------------------------------------------------------------------
WITH RECURSIVE dependencia AS (
    SELECT id_punto AS id_ancestro, id_punto AS id_descendiente
    FROM punto_acopio
    UNION ALL
    SELECT d.id_ancestro, h.id_punto
    FROM dependencia d
    JOIN punto_acopio h ON h.id_punto_padre = d.id_descendiente
)
SELECT a.nombre                                AS punto,
       t.nombre                                AS tipo,
       COUNT(DISTINCT e.id_entrega)            AS entregas,
       COALESCE(SUM(de.peso_kg), 0)            AS kilos_acumulados
FROM dependencia d
JOIN punto_acopio a       ON a.id_punto = d.id_ancestro
JOIN tipo_punto t         ON t.id_tipo_punto = a.id_tipo_punto
LEFT JOIN entrega e       ON e.id_punto = d.id_descendiente
LEFT JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
GROUP BY a.id_punto, a.nombre, t.nombre, t.nivel
ORDER BY t.nivel, kilos_acumulados DESC;

-- ---------------------------------------------------------------------
-- C3. JOIN MÚLTIPLE: registro detallado de entregas de noviembre
-- Trazabilidad completa: quién entregó, dónde, quién recibió, qué
-- material, cuántos kilos y cuántos puntos generó.
-- ---------------------------------------------------------------------
SELECT e.id_entrega,
       e.fecha_entrega,
       s.nombre      AS socio,
       p.nombre      AS punto_limpio,
       m.nombre      AS monitor,
       mat.nombre    AS material,
       de.peso_kg,
       de.puntos_otorgados
FROM entrega e
JOIN socio s            ON s.id_socio = e.id_socio
JOIN punto_acopio p     ON p.id_punto = e.id_punto
JOIN monitor m          ON m.id_monitor = e.id_monitor
JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
JOIN material mat       ON mat.id_material = de.id_material
WHERE e.fecha_entrega BETWEEN '2026-11-01' AND '2026-11-30'
ORDER BY e.fecha_entrega, e.id_entrega, mat.nombre;

-- ---------------------------------------------------------------------
-- C4. LEFT JOIN: actividad de cada punto limpio en noviembre,
-- incluidos los puntos que no recibieron entregas (muestran 0).
-- ---------------------------------------------------------------------
SELECT p.nombre                          AS punto_limpio,
       c.nombre                          AS comuna,
       COUNT(DISTINCT e.id_entrega)      AS entregas_noviembre,
       COALESCE(SUM(de.peso_kg), 0)      AS kilos_noviembre
FROM punto_acopio p
JOIN tipo_punto t  ON t.id_tipo_punto = p.id_tipo_punto
JOIN comuna c      ON c.id_comuna = p.id_comuna
LEFT JOIN entrega e
       ON e.id_punto = p.id_punto
      AND e.fecha_entrega BETWEEN '2026-11-01' AND '2026-11-30'
LEFT JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
WHERE t.nivel = 3
GROUP BY p.id_punto, p.nombre, c.nombre
ORDER BY kilos_noviembre DESC;

-- ---------------------------------------------------------------------
-- C5. AGREGACIÓN + HAVING: impacto ambiental por categoría
-- Kilos recuperados y puntos entregados por categoría de residuo; solo
-- categorías con más de 20 kg (informe para la municipalidad).
-- ---------------------------------------------------------------------
SELECT cm.nombre                       AS categoria,
       COUNT(*)                        AS registros,
       SUM(de.peso_kg)                 AS kilos_recuperados,
       ROUND(AVG(de.peso_kg), 2)       AS promedio_kg_por_registro,
       SUM(de.puntos_otorgados)        AS puntos_entregados
FROM detalle_entrega de
JOIN material mat           ON mat.id_material = de.id_material
JOIN categoria_material cm  ON cm.id_categoria = mat.id_categoria
GROUP BY cm.id_categoria, cm.nombre
HAVING SUM(de.peso_kg) > 20
ORDER BY kilos_recuperados DESC;

-- ---------------------------------------------------------------------
-- C6. AGREGACIÓN POR MES: evolución mensual de kilos recuperados
-- Evidencia del impacto ante fondos concursables.
-- ---------------------------------------------------------------------
SELECT DATE_FORMAT(e.fecha_entrega, '%Y-%m')  AS mes,
       COUNT(DISTINCT e.id_entrega)           AS entregas,
       COUNT(DISTINCT e.id_socio)             AS socios_participantes,
       SUM(de.peso_kg)                        AS kilos_recuperados
FROM entrega e
JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
GROUP BY DATE_FORMAT(e.fecha_entrega, '%Y-%m')
ORDER BY mes;

-- ---------------------------------------------------------------------
-- C7. RANKING DE SOCIOS: puntos verdes acumulados
-- Combina el saldo que mantiene el trigger con estadísticas de entregas.
-- ---------------------------------------------------------------------
SELECT RANK() OVER (ORDER BY s.puntos_verdes DESC) AS posicion,
       s.nombre,
       s.tipo_socio,
       COUNT(DISTINCT e.id_entrega)               AS entregas,
       SUM(de.peso_kg)                            AS kilos_totales,
       s.puntos_verdes
FROM socio s
JOIN entrega e          ON e.id_socio = s.id_socio
JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
GROUP BY s.id_socio, s.nombre, s.tipo_socio, s.puntos_verdes
ORDER BY posicion;

-- ---------------------------------------------------------------------
-- C8. BALANCE DE MATERIAL: recibido, vendido y en bodega
-- Compara los kilos recibidos con los vendidos en órdenes no anuladas.
-- ---------------------------------------------------------------------
SELECT mat.nombre                                       AS material,
       COALESCE(r.kilos_recibidos, 0)                   AS kilos_recibidos,
       COALESCE(v.kilos_vendidos, 0)                    AS kilos_vendidos,
       COALESCE(r.kilos_recibidos, 0)
         - COALESCE(v.kilos_vendidos, 0)                AS kilos_en_bodega,
       COALESCE(v.ingresos, 0)                          AS ingresos_clp
FROM material mat
LEFT JOIN (SELECT id_material, SUM(peso_kg) AS kilos_recibidos
           FROM detalle_entrega
           GROUP BY id_material) r ON r.id_material = mat.id_material
LEFT JOIN (SELECT dd.id_material,
                  SUM(dd.kilos)               AS kilos_vendidos,
                  SUM(dd.kilos * dd.precio_kg) AS ingresos
           FROM detalle_despacho dd
           JOIN orden_despacho o ON o.id_orden = dd.id_orden
           WHERE o.estado <> 'ANULADA'
           GROUP BY dd.id_material) v ON v.id_material = mat.id_material
ORDER BY ingresos_clp DESC;

-- ---------------------------------------------------------------------
-- C9. VENTAS A PLANTAS RECICLADORAS: detalle de cada orden de despacho
-- ---------------------------------------------------------------------
SELECT o.id_orden,
       pl.razon_social                      AS planta,
       o.fecha_emision,
       o.fecha_retiro,
       o.estado,
       COUNT(dd.id_material)                AS materiales,
       SUM(dd.kilos)                        AS kilos_vendidos,
       o.monto_total
FROM orden_despacho o
JOIN planta_recicladora pl ON pl.id_planta = o.id_planta
JOIN detalle_despacho dd   ON dd.id_orden = o.id_orden
GROUP BY o.id_orden, pl.razon_social, o.fecha_emision, o.fecha_retiro,
         o.estado, o.monto_total
ORDER BY o.fecha_emision;

-- ---------------------------------------------------------------------
-- C10. JSON: condiciones de recepción leídas desde la ficha técnica
-- JSON_EXTRACT obtiene un valor; JSON_CONTAINS filtra por contenido.
-- Materiales que exigen retirar la etiqueta antes de entregarlos.
-- ---------------------------------------------------------------------
SELECT mat.nombre,
       JSON_UNQUOTE(JSON_EXTRACT(mat.ficha_tecnica, '$.polimero'))       AS polimero,
       JSON_EXTRACT(mat.ficha_tecnica, '$.codigo_resina')                AS codigo_resina,
       JSON_UNQUOTE(JSON_EXTRACT(mat.ficha_tecnica, '$.nivel_limpieza')) AS nivel_limpieza
FROM material mat
WHERE JSON_CONTAINS(mat.ficha_tecnica, 'true', '$.retiro_etiqueta');

-- ---------------------------------------------------------------------
-- C11. JSON: materiales con componentes peligrosos
-- JSON_CONTAINS_PATH detecta si la ficha declara esa clave.
-- ---------------------------------------------------------------------
SELECT mat.nombre,
       cm.nombre                                                         AS categoria,
       JSON_EXTRACT(mat.ficha_tecnica, '$.componentes_peligrosos')       AS componentes_peligrosos,
       JSON_UNQUOTE(JSON_EXTRACT(mat.ficha_tecnica, '$.estado_bateria')) AS estado_bateria
FROM material mat
JOIN categoria_material cm ON cm.id_categoria = mat.id_categoria
WHERE JSON_CONTAINS_PATH(mat.ficha_tecnica, 'one', '$.componentes_peligrosos');

-- ---------------------------------------------------------------------
-- C12. JSON_TABLE: lista de exclusiones por material
-- Convierte el arreglo JSON "excluye" en filas, para imprimir la cartilla
-- de "qué NO recibimos" de cada punto limpio.
-- ---------------------------------------------------------------------
SELECT mat.nombre AS material,
       jt.excluye AS no_se_recibe
FROM material mat,
     JSON_TABLE(mat.ficha_tecnica, '$.excluye[*]'
                COLUMNS (excluye VARCHAR(80) PATH '$')) AS jt
ORDER BY mat.nombre, jt.excluye;

-- ---------------------------------------------------------------------
-- C13. AUDITORÍA: alertas de entregas sobre 50 kg pendientes de revisión
-- ---------------------------------------------------------------------
SELECT a.id_alerta,
       e.fecha_entrega,
       s.nombre        AS socio,
       s.tipo_socio,
       p.nombre        AS punto_limpio,
       a.peso_total_kg,
       a.estado
FROM alerta_entrega a
JOIN entrega e      ON e.id_entrega = a.id_entrega
JOIN socio s        ON s.id_socio = e.id_socio
JOIN punto_acopio p ON p.id_punto = e.id_punto
WHERE a.estado = 'PENDIENTE'
ORDER BY a.peso_total_kg DESC;

-- ---------------------------------------------------------------------
-- C14. CONTINGENCIA: resultado de cada campaña
-- Kilos recolectados y puntos extra que otorgó el multiplicador.
-- ---------------------------------------------------------------------
SELECT c.nombre                                   AS campania,
       c.tipo_campania,
       c.multiplicador_puntos,
       COUNT(DISTINCT e.id_entrega)               AS entregas,
       COUNT(DISTINCT e.id_socio)                 AS socios,
       SUM(de.peso_kg)                            AS kilos,
       SUM(de.puntos_otorgados)                   AS puntos_otorgados,
       ROUND(SUM(de.puntos_otorgados)
             - SUM(de.peso_kg * mat.puntos_por_kg), 2) AS puntos_extra_campania
FROM campania c
JOIN entrega e          ON e.id_campania = c.id_campania
JOIN detalle_entrega de ON de.id_entrega = e.id_entrega
JOIN material mat       ON mat.id_material = de.id_material
GROUP BY c.id_campania, c.nombre, c.tipo_campania, c.multiplicador_puntos
ORDER BY c.fecha_inicio;

-- ---------------------------------------------------------------------
-- C15. ANÁLISIS DE RENDIMIENTO CON EXPLAIN
-- EXPLAIN muestra el plan de ejecución sin ejecutar la consulta:
-- type = range/ref indica acceso por índice; type = ALL, recorrido completo.
-- ---------------------------------------------------------------------
-- Sin índice (se ignora a propósito para comparar): type = ALL
EXPLAIN SELECT id_entrega, fecha_entrega, id_socio
FROM entrega IGNORE INDEX (idx_entrega_fecha, idx_entrega_punto_fecha)
WHERE fecha_entrega BETWEEN '2026-11-01' AND '2026-11-30';

-- Con índice: type = range sobre idx_entrega_fecha
EXPLAIN SELECT id_entrega, fecha_entrega, id_socio
FROM entrega
WHERE fecha_entrega BETWEEN '2026-11-01' AND '2026-11-30';

EXPLAIN
SELECT p.nombre, COUNT(e.id_entrega) AS entregas
FROM punto_acopio p
LEFT JOIN entrega e
       ON e.id_punto = p.id_punto
      AND e.fecha_entrega BETWEEN '2026-11-01' AND '2026-11-30'
GROUP BY p.id_punto, p.nombre;

EXPLAIN
SELECT a.id_alerta, a.id_entrega, a.peso_total_kg
FROM alerta_entrega a
WHERE a.estado = 'PENDIENTE';

-- =====================================================================
-- 5. DML DE OPERACIÓN (ejemplos de uso diario)
-- =====================================================================

-- 5.1 Registrar una entrega nueva: el trigger calcula los puntos,
--     actualiza el saldo y, como supera 50 kg, genera la alerta.
INSERT INTO entrega (id_socio, id_punto, id_monitor, fecha_entrega, observacion)
VALUES (11, 9, 5, '2026-11-27', 'Entrega de fin de mes del comercio');
SET @id_entrega_nueva = LAST_INSERT_ID();

INSERT INTO detalle_entrega (id_entrega, id_material, peso_kg) VALUES
    (@id_entrega_nueva, 6, 36.50),
    (@id_entrega_nueva, 1, 18.20);

SELECT de.id_material, de.peso_kg, de.puntos_otorgados, s.puntos_verdes AS saldo_socio
FROM detalle_entrega de
JOIN entrega e ON e.id_entrega = de.id_entrega
JOIN socio s   ON s.id_socio = e.id_socio
WHERE de.id_entrega = @id_entrega_nueva;

-- 5.2 La directiva revisa una alerta y la marca como revisada.
UPDATE alerta_entrega
SET estado = 'REVISADA'
WHERE id_entrega = 1;

-- 5.3 Cambian las condiciones de recepción del PET: se actualiza solo
--     la ficha JSON, sin modificar la estructura de la tabla.
UPDATE material
SET ficha_tecnica = JSON_SET(ficha_tecnica,
                             '$.nivel_limpieza', 'enjuagado y seco',
                             '$.color_aceptado', 'transparente o celeste')
WHERE nombre = 'Botellas PET';

SELECT nombre, ficha_tecnica FROM material WHERE nombre = 'Botellas PET';

-- 5.4 Baja lógica: un punto limpio deja de operar sin borrar su historial.
UPDATE punto_acopio SET activo = 0 WHERE nombre = 'Punto Limpio Barrio Yungay';
UPDATE punto_acopio SET activo = 1 WHERE nombre = 'Punto Limpio Barrio Yungay';

-- =====================================================================
-- 6. DCL - SEGURIDAD Y ROLES
-- Dos perfiles diferenciados:
--   administrador_cooperativa: privilegios totales sobre la estructura
--                              y los datos de la base.
--   monitor_terreno:           consulta catálogos e inserta entregas.
--                              No modifica ni borra datos, no ve el
--                              contacto de los socios ni las ventas.
-- Las contraseñas son de ejemplo y deben cambiarse en producción.
-- =====================================================================

DROP USER IF EXISTS 'admin_eco'@'localhost';
DROP USER IF EXISTS 'monitor_eco'@'localhost';
DROP ROLE IF EXISTS administrador_cooperativa;
DROP ROLE IF EXISTS monitor_terreno;

CREATE ROLE administrador_cooperativa;
CREATE ROLE monitor_terreno;

-- Perfil administrador: todos los privilegios sobre la base.
GRANT ALL PRIVILEGES ON ecobarrio_circular.* TO administrador_cooperativa;

-- Perfil monitor: consulta de catálogos.
GRANT SELECT ON ecobarrio_circular.comuna             TO monitor_terreno;
GRANT SELECT ON ecobarrio_circular.tipo_punto         TO monitor_terreno;
GRANT SELECT ON ecobarrio_circular.punto_acopio       TO monitor_terreno;
GRANT SELECT ON ecobarrio_circular.categoria_material TO monitor_terreno;
GRANT SELECT ON ecobarrio_circular.material           TO monitor_terreno;
GRANT SELECT ON ecobarrio_circular.campania           TO monitor_terreno;

-- Solo las columnas necesarias para identificar al socio y al monitor
-- (privilegio por columna: no ve teléfono, correo, dirección ni saldo).
GRANT SELECT (id_socio, rut, nombre, tipo_socio, activo)
    ON ecobarrio_circular.socio TO monitor_terreno;
GRANT SELECT (id_monitor, nombre, id_punto, activo)
    ON ecobarrio_circular.monitor TO monitor_terreno;

-- Inserción de entregas y su detalle. Los puntos y las alertas los
-- calculan los triggers con los privilegios de su definidor, por lo que
-- el monitor no necesita permisos sobre socio ni alerta_entrega.
GRANT INSERT ON ecobarrio_circular.entrega         TO monitor_terreno;
GRANT INSERT ON ecobarrio_circular.detalle_entrega TO monitor_terreno;

-- Usuarios de ejemplo y asignación de roles.
CREATE USER 'admin_eco'@'localhost'   IDENTIFIED BY 'Admin.Eco2026';
CREATE USER 'monitor_eco'@'localhost' IDENTIFIED BY 'Monitor.Eco2026';

GRANT administrador_cooperativa TO 'admin_eco'@'localhost';
GRANT monitor_terreno           TO 'monitor_eco'@'localhost';

-- Rol activo al iniciar sesión. MySQL 8 y MariaDB usan una sintaxis
-- distinta: cada motor ejecuta solo el comentario que le corresponde.
/*!80000 SET DEFAULT ROLE administrador_cooperativa TO 'admin_eco'@'localhost' */
/*M!100500 SET DEFAULT ROLE administrador_cooperativa FOR 'admin_eco'@'localhost' */;
/*!80000 SET DEFAULT ROLE monitor_terreno TO 'monitor_eco'@'localhost' */
/*M!100500 SET DEFAULT ROLE monitor_terreno FOR 'monitor_eco'@'localhost' */;

-- Verificación de privilegios por perfil.
SHOW GRANTS FOR administrador_cooperativa;
SHOW GRANTS FOR monitor_terreno;

-- Ejemplo de revocación: el monitor deja de ver las campañas.
-- REVOKE SELECT ON ecobarrio_circular.campania FROM monitor_terreno;

-- =====================================================================
-- Fin del script
-- =====================================================================
