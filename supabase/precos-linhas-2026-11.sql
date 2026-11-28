-- Portal Vanguarda: linhas de preço no Administrador > Preço e períodos
-- Rode no Supabase DEPOIS do precos-selos-2026-11.sql: SQL Editor > New query > colar este arquivo inteiro > Run.
-- Pode rodar de novo; não apaga nada e não muda o preço já salvo.
--
-- O que muda em config_site.apoio (gravado só pelo administrador, em admin_config_salvar):
--   - vanguardistas: número de vanguardistas usado para calcular o valor total de cada linha no painel.
--   - precos: lista de linhas { meses, valor_unitario }, uma por período, cada uma com o seu preço
--     (R$ por vanguardista, a cada mês). O Apoiar e a cobrança (api/asaas/cobranca.js) usam o preço da linha
--     do período escolhido; "Outro" usa a linha de maior período que não passe dos meses digitados, e a
--     assinatura usa a linha de 1 mês (ou a primeira). valor_unitario e periodos continuam gravados,
--     tirados das linhas, para quem ainda lê o formato antigo.
-- Sem este arquivo, o painel salva só o preço da primeira linha para todos os períodos.

create or replace function public.admin_config_salvar(p_chave text, p_valor jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  k text;
  v jsonb;
  c text;
  per jsonb;
  lin jsonb;
begin
  perform public._exigir_admin();
  if p_chave not in ('simuladores', 'apoio', 'selos') then raise exception 'configuração desconhecida'; end if;
  if jsonb_typeof(p_valor) <> 'object' then raise exception 'valor inválido'; end if;

  if p_chave = 'apoio' then
    if jsonb_typeof(p_valor -> 'valor_unitario') <> 'number'
       or (p_valor ->> 'valor_unitario')::numeric <= 0 or (p_valor ->> 'valor_unitario')::numeric > 100000 then
      raise exception 'valor unitário inválido';
    end if;
    per := p_valor -> 'periodos';
    if jsonb_typeof(per) <> 'array' or jsonb_array_length(per) < 1 or jsonb_array_length(per) > 12 then
      raise exception 'informe de 1 a 12 períodos';
    end if;
    for v in select * from jsonb_array_elements(per) loop
      if jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric <> trunc((v #>> '{}')::numeric)
         or (v #>> '{}')::numeric < 1 or (v #>> '{}')::numeric > 120 then
        raise exception 'cada período deve ser um número inteiro de meses, de 1 a 120';
      end if;
    end loop;
    if (select count(distinct x) from jsonb_array_elements_text(per) x) <> jsonb_array_length(per) then
      raise exception 'períodos repetidos';
    end if;
    -- vanguardistas: quantidade de referência para o valor total das linhas (só a aba Administrador usa)
    if p_valor ? 'vanguardistas' and (jsonb_typeof(p_valor -> 'vanguardistas') <> 'number'
       or (p_valor ->> 'vanguardistas')::numeric <> trunc((p_valor ->> 'vanguardistas')::numeric)
       or (p_valor ->> 'vanguardistas')::numeric < 1 or (p_valor ->> 'vanguardistas')::numeric > 1000) then
      raise exception 'número de vanguardistas inválido (de 1 a 1000)';
    end if;
    -- precos: uma linha por período, cada uma com o seu valor unitário (R$ por vanguardista, a cada mês)
    lin := p_valor -> 'precos';
    if lin is not null and jsonb_typeof(lin) <> 'null' then
      if jsonb_typeof(lin) <> 'array' or jsonb_array_length(lin) > 12 then raise exception 'linhas de preço inválidas'; end if;
      for v in select * from jsonb_array_elements(lin) loop
        if jsonb_typeof(v) <> 'object' or jsonb_typeof(v -> 'meses') <> 'number' or jsonb_typeof(v -> 'valor_unitario') <> 'number'
           or (v ->> 'meses')::numeric <> trunc((v ->> 'meses')::numeric) or (v ->> 'meses')::numeric < 1 or (v ->> 'meses')::numeric > 120
           or (v ->> 'valor_unitario')::numeric <= 0 or (v ->> 'valor_unitario')::numeric > 100000 then
          raise exception 'cada linha de preço precisa de um preço maior que zero e de 1 a 120 meses';
        end if;
      end loop;
      if (select count(distinct x ->> 'meses') from jsonb_array_elements(lin) x) <> jsonb_array_length(lin) then
        raise exception 'períodos repetidos nas linhas de preço';
      end if;
      lin := (select jsonb_agg(jsonb_build_object('meses', (x ->> 'meses')::int, 'valor_unitario', round((x ->> 'valor_unitario')::numeric, 2))
                               order by (x ->> 'meses')::int) from jsonb_array_elements(lin) x);
    else
      lin := null;
    end if;
    p_valor := jsonb_strip_nulls(jsonb_build_object(
      'vanguardistas', (p_valor ->> 'vanguardistas')::int,
      'precos', lin,
      'valor_unitario', round((p_valor ->> 'valor_unitario')::numeric, 2),
      'periodos', (select jsonb_agg(x::int order by x::int) from jsonb_array_elements_text(per) x),
      'outro', coalesce((p_valor ->> 'outro')::boolean, true),
      'assinatura', coalesce((p_valor ->> 'assinatura')::boolean, true)));
  elsif p_chave = 'selos' then
    for k, v in select * from jsonb_each(p_valor) loop
      if k !~ '^[a-z0-9]{1,20}$' or jsonb_typeof(v) <> 'object' then raise exception 'selo inválido: %', k; end if;
      foreach c in array array['valor', 'vanguardistas', 'convidados', 'meses'] loop
        if v ? c and (jsonb_typeof(v -> c) <> 'number' or (v ->> c)::numeric < 0 or (v ->> c)::numeric > 10000000) then
          raise exception 'requisito inválido em %: %', k, c;
        end if;
      end loop;
      if (v ? 'nome' and length(coalesce(v ->> 'nome', '')) > 80)
         or (v ? 'sigla' and length(coalesce(v ->> 'sigla', '')) > 6)
         or (v ? 'cat' and length(coalesce(v ->> 'cat', '')) > 40) then
        raise exception 'texto longo demais em %', k;
      end if;
    end loop;
  end if;

  insert into public.config_site (chave, valor) values (p_chave, p_valor)
  on conflict (chave) do update set valor = excluded.valor, atualizado_em = now();
  return p_valor;
end;
$$;
revoke all on function public.admin_config_salvar(text, jsonb) from public, anon;
grant execute on function public.admin_config_salvar(text, jsonb) to authenticated;
