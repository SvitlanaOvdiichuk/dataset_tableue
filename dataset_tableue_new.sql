
-- 1. URL Decoding Function

CREATE OR REPLACE FUNCTION pg_temp.decode_url_part(p varchar)
RETURNS varchar AS
$$
SELECT convert_from(
    CAST(
        E'\\x' ||
        COALESCE(
            string_agg(
                CASE
                    WHEN length(r.m[1]) = 1
                        THEN encode(
                            convert_to(r.m[1], 'UTF8'),
                            'hex'
                        )
                    ELSE substring(r.m[1] FROM 2 FOR 2)
                END,
                '' ORDER BY r.ord
            ),
            ''
        ) AS bytea
    ),
    'UTF8'
)
FROM regexp_matches(
    replace($1, '+', ' '),
    '%[0-9a-f][0-9a-f]|.',
    'gi'
) WITH ORDINALITY AS r(m, ord);

$$ LANGUAGE SQL IMMUTABLE STRICT;


-- 2. Combining Facebook and Google Ads Data

WITH all_ads_data AS (

    SELECT
        fabd.ad_date,
        fabd.url_parameters,
        'Facebook' AS source,
        fc.campaign_name,
        fa.adset_name,

        COALESCE(fabd.spend, 0) AS spend,
        COALESCE(fabd.impressions, 0) AS impressions,
        COALESCE(fabd.reach, 0) AS reach,
        COALESCE(fabd.clicks, 0) AS clicks,
        COALESCE(fabd.leads, 0) AS leads,
        COALESCE(fabd.value, 0) AS value

    FROM facebook_ads_basic_daily AS fabd

    LEFT JOIN facebook_campaign AS fc
        ON fabd.campaign_id = fc.campaign_id

    LEFT JOIN facebook_adset AS fa
        ON fabd.adset_id = fa.adset_id

    UNION ALL

    SELECT
        gabd.ad_date,
        gabd.url_parameters,
        'Google' AS source,
        gabd.campaign_name,
        gabd.adset_name,

        COALESCE(gabd.spend, 0) AS spend,
        COALESCE(gabd.impressions, 0) AS impressions,
        COALESCE(gabd.reach, 0) AS reach,
        COALESCE(gabd.clicks, 0) AS clicks,
        COALESCE(gabd.leads, 0) AS leads,
        COALESCE(gabd.value, 0) AS value

    FROM google_ads_basic_daily AS gabd
),

-- 3. UTM Campaign Decoding

prepared_data AS (

    SELECT
        ad_date,
        source,
        campaign_name,
        adset_name,

        LOWER(
            pg_temp.decode_url_part(
                substring(
                    url_parameters
                    FROM '(?:^|&)utm_campaign=([^&]*)'
                )
            )
        ) AS utm_campaign,

        spend,
        impressions,
        reach,
        clicks,
        leads,
        value

    FROM all_ads_data
)

-- 4. Final Dataset for Tableau

SELECT
    ad_date,
    source,
    campaign_name,
    adset_name,
    utm_campaign,

    SUM(spend) AS total_spend,
    SUM(clicks) AS total_clicks,
    SUM(impressions) AS total_impressions,
    SUM(reach) AS total_reach,
    SUM(leads) AS total_leads,
    SUM(value) AS total_value

FROM prepared_data

WHERE ad_date IS NOT NULL

GROUP BY
    ad_date,
    source,
    campaign_name,
    adset_name,
    utm_campaign

ORDER BY
    ad_date,
    source,
    campaign_name,
    adset_name;
