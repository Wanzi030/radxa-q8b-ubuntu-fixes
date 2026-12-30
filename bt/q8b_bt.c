// SPDX-License-Identifier: GPL-2.0-only
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/of_platform.h>
#include <linux/pwrseq/consumer.h>

static struct pwrseq_desc *bt;

static int __init q8b_bt_init(void)
{
	struct device_node *np;
	struct platform_device *hub;
	int ret;

	if (!of_machine_is_compatible("radxa,dragon-q8b"))
		return -ENODEV;
	np = of_find_node_by_path("/soc@0/usb@a4f8800/usb@a400000/hub@3");
	if (!np)
		return -ENODEV;
	hub = of_find_device_by_node(np);
	of_node_put(np);
	if (!hub)
		return -ENODEV;

	/* 此版内核将 M.2 的 W_DISABLE2# 命名为 uart，蓝牙数据仍走 USB。 */
	bt = pwrseq_get(&hub->dev, "uart");
	put_device(&hub->dev);
	if (IS_ERR(bt))
		return PTR_ERR(bt);
	ret = pwrseq_enable(bt);
	if (ret)
		pwrseq_put(bt);
	return ret;
}

static void __exit q8b_bt_exit(void)
{
	pwrseq_put(bt);
}
module_init(q8b_bt_init);
module_exit(q8b_bt_exit);
MODULE_LICENSE("GPL");
