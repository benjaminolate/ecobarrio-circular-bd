# EcoBarrio Circular

Proyecto final de Base de Datos (ICID2241), Universidad Gabriela Mistral.
Benjamin Olate y Cristóbal González. Docente: Sebastián Cabezas. 6.º semestre, 2026.

Base de datos relacional para una cooperativa de reciclaje de la Región Metropolitana.

## Archivos

- ecobarrio_circular.sql: tablas, triggers, datos de ejemplo, consultas y roles.
- der_ecobarrio.png: diagrama entidad-relación.

## Ejecución

Motor: MySQL 8 (también compatible con MariaDB 10.6 o superior).

Ejecutar el script completo como root: source ecobarrio_circular.sql

El script elimina y vuelve a crear la base ecobarrio_circular, los roles y los usuarios.

## Usuarios de prueba

- admin_eco / Admin.Eco2026 (rol administrador_cooperativa)
- monitor_eco / Monitor.Eco2026 (rol monitor_terreno)

Los datos de ejemplo son ficticios.
