-- Portal Vanguarda: o simulador "Formação do preço" passa a se chamar "Formação da meta de faturamento".
-- Rode no Supabase: SQL Editor > New query > colar este arquivo inteiro > Run. Pode rodar de novo; só troca o nome antigo.
-- Mantém a caixa: "FORMAÇÃO DO PREÇO" vira "FORMAÇÃO DA META DE FATURAMENTO"; "Formação do preço" vira "Formação da meta de faturamento".
update public.config_site c
set valor = coalesce((
  select jsonb_object_agg(e.key,
    case when jsonb_typeof(e.value) = 'object' and lower(trim(e.value->>'nome')) = 'formação do preço'
      then jsonb_set(e.value, '{nome}', to_jsonb(
        case when e.value->>'nome' = upper(e.value->>'nome') then 'FORMAÇÃO DA META DE FATURAMENTO'
             else 'Formação da meta de faturamento' end))
      else e.value end)
  from jsonb_each(c.valor) e), c.valor)
where c.chave = 'simuladores' and jsonb_typeof(c.valor) = 'object';

-- Confere: deve mostrar o nome novo.
select k as simulador, valor->k->>'nome' as nome from public.config_site, jsonb_object_keys(valor) k where chave = 'simuladores';
