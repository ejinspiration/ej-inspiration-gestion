-- Notas e imágenes privadas para cada cotización. Conserva el acceso RLS existente.
alter table public.cotizaciones
  add column if not exists notas_cliente text,
  add column if not exists imagenes_cotizacion jsonb not null default '[]'::jsonb;

alter table public.cotizaciones
  add constraint cotizaciones_notas_cliente_limit check (char_length(notas_cliente) <= 3000),
  add constraint cotizaciones_imagenes_limit check (
    case when jsonb_typeof(imagenes_cotizacion) = 'array'
      then jsonb_array_length(imagenes_cotizacion) <= 6 and octet_length(imagenes_cotizacion::text) <= 2400100
      else false end
  );

-- Invoca las rutinas existentes y guarda las notas, imágenes y datos del cliente
-- en la misma transacción, sin cambiar las funciones antiguas.
create or replace function public.ej_guardar_cotizacion_adjuntos(
  p_cotizacion_id uuid,
  p_cliente_id uuid,
  p_valida_hasta date,
  p_observaciones text,
  p_descuento numeric,
  p_detalles jsonb,
  p_cliente_nombre text,
  p_cliente_cedula_ruc text,
  p_cliente_telefono text,
  p_cliente_instagram text,
  p_notas_cliente text,
  p_imagenes jsonb
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_result jsonb;
  v_id uuid;
  v_image jsonb;
  v_text text;
begin
  if not coalesce(public.is_active_admin(), false) then
    raise exception 'Usuario no autorizado.';
  end if;
  if p_valida_hasta is null then raise exception 'Indica hasta cuándo es válida.'; end if;
  if coalesce(char_length(p_notas_cliente),0) > 3000 then
    raise exception 'Las notas no pueden superar 3000 caracteres.';
  end if;
  if p_imagenes is null or jsonb_typeof(p_imagenes) <> 'array' then
    raise exception 'Formato de imágenes inválido.';
  end if;
  if jsonb_array_length(p_imagenes) > 6 or octet_length(p_imagenes::text) > 2400100 then
    raise exception 'Se permiten hasta seis imágenes por cotización.';
  end if;
  for v_image in select value from jsonb_array_elements(p_imagenes) loop
    v_text := v_image #>> '{}';
    if jsonb_typeof(v_image) <> 'string' or char_length(v_text) > 400000
       or v_text !~ '^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' then
      raise exception 'Imagen inválida. Adjunta una imagen desde el formulario.';
    end if;
  end loop;
  if p_cotizacion_id is null then
    v_result := public.registrar_cotizacion(p_cliente_id,p_valida_hasta,p_observaciones,p_descuento,p_detalles);
    v_id := (v_result->>'id')::uuid;
  else
    v_result := public.editar_cotizacion(p_cotizacion_id,p_cliente_id,p_valida_hasta,p_observaciones,p_descuento,p_detalles,
      p_cliente_nombre,p_cliente_cedula_ruc,p_cliente_telefono,p_cliente_instagram);
    v_id := p_cotizacion_id;
  end if;
  update public.cotizaciones set
    cliente_nombre=nullif(trim(p_cliente_nombre),''),
    cliente_cedula_ruc=nullif(trim(p_cliente_cedula_ruc),''),
    cliente_telefono=nullif(trim(p_cliente_telefono),''),
    cliente_instagram=nullif(trim(p_cliente_instagram),''),
    notas_cliente=nullif(trim(p_notas_cliente),''),
    imagenes_cotizacion=p_imagenes
  where id=v_id;
  if not found then raise exception 'No se pudieron guardar los adjuntos de la cotización.'; end if;
  return v_result;
end
$function$;
revoke all on function public.ej_guardar_cotizacion_adjuntos(uuid,uuid,date,text,numeric,jsonb,text,text,text,text,text,jsonb) from public, anon;
grant execute on function public.ej_guardar_cotizacion_adjuntos(uuid,uuid,date,text,numeric,jsonb,text,text,text,text,text,jsonb) to authenticated;
notify pgrst, 'reload schema';
