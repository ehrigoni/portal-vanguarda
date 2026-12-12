-- Portal Vanguarda: o campo "Gasto total com pessoal R$" dos simuladores passa a se chamar "Gasto com transporte R$".
-- Rode no Supabase: SQL Editor > New query > colar este arquivo inteiro > Run. Pode rodar de novo; só troca esse nome.
-- Não mexe no card calculado "Gasto total de pessoal" (número de pessoas × salário médio), que não é campo salvo no banco.
update public.config_site c
set valor = coalesce((
  select jsonb_object_agg(e.key,
    case when jsonb_typeof(e.value) = 'object' and jsonb_typeof(e.value->'campos') = 'array'
      then jsonb_set(e.value, '{campos}', (
        select coalesce(jsonb_agg(
          case when jsonb_typeof(x.campo) = 'object'
                    and regexp_replace(lower(trim(x.campo->>'rotulo')), '\s+', ' ', 'g') in ('gasto total com pessoal', 'gasto total com pessoal r$')
            then jsonb_set(x.campo, '{rotulo}', to_jsonb('Gasto com transporte R$'::text))
            else x.campo end order by x.n), '[]'::jsonb)
        from jsonb_array_elements(e.value->'campos') with ordinality as x(campo, n)))
      else e.value end)
  from jsonb_each(c.valor) e), c.valor)
where c.chave = 'simuladores' and jsonb_typeof(c.valor) = 'object';

-- Confere: deve listar "Gasto com transporte R$" e nenhum "Gasto total com pessoal".
select k as simulador, campo->>'rotulo' as campo
from public.config_site, jsonb_object_keys(valor) k, jsonb_array_elements(case when jsonb_typeof(valor->k->'campos') = 'array' then valor->k->'campos' else '[]'::jsonb end) campo
where chave = 'simuladores' and (campo->>'rotulo' ilike '%transporte%' or campo->>'rotulo' ilike '%com pessoal%');
