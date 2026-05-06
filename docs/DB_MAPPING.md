# Database Mapping

## Agent1

| Service | Suggested Database |
|---|---|
| inventoryService | agent1_inventory_db |
| productService | agent1_product_db |
| orderService | agent1_order_db |
| revenueService | agent1_revenue_db |

## Agent2

| Service | Suggested Database |
|---|---|
| inventoryService | agent2_inventory_db |
| productService | agent2_product_db |
| orderService | agent2_order_db |
| revenueService | agent2_revenue_db |

## Manager (Optional, if needed by service design)

| Service | Suggested Database |
|---|---|
| dataAggregationService | manager_data_aggregation_db |
| centralAnalyticsService | manager_central_analytics_db |
| reportService | manager_report_db |
| masterDataService | manager_master_data_db |
| alertService | manager_alert_db |
| automationActionService | manager_automation_action_db |

## Notes

1. Keep credentials in Kubernetes Secret objects, not in ConfigMap.
2. Use SSL-enabled JDBC URLs for RDS/Aurora.
3. Add connection pool limits to avoid DB overload during spikes.
