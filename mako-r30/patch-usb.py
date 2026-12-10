from pathlib import Path
import hashlib, sys

p = Path(sys.argv[1])
raw = p.read_bytes()
blob = hashlib.sha1(b"blob " + str(len(raw)).encode() + b"\0" + raw).hexdigest()
assert blob == "3ab3daa78e3401ae1f7ea24b597efac4298f8976", f"Unexpected driver: {blob}"
s = raw.decode()
probe = s.index("static int ci_hdrc_msm_probe(")
start = s.index("\tret = clk_prepare_enable(ci->fs_clk);", probe)
end = s.index("\tret = ci_hdrc_msm_mux_phy(ci, pdev);", start)
replacement = r"""	/* ProjectMako R30: enable bus clocks before USB reset. */
	ret = clk_prepare_enable(ci->core_clk);
	if (ret)
		return dev_err_probe(&pdev->dev, ret, "R30: core clock failed\n");

	ret = clk_prepare_enable(ci->iface_clk);
	if (ret) {
		dev_err_probe(&pdev->dev, ret, "R30: iface clock failed\n");
		goto err_iface;
	}

	ret = clk_prepare_enable(ci->fs_clk);
	if (ret) {
		dev_err_probe(&pdev->dev, ret, "R30: transceiver clock failed\n");
		goto err_mux;
	}

	ret = reset_control_assert(reset);
	if (ret) {
		dev_err_probe(&pdev->dev, ret, "R30: reset assert failed\n");
		goto err_fs;
	}

	usleep_range(10000, 12000);

	ret = reset_control_deassert(reset);
	if (ret) {
		dev_err_probe(&pdev->dev, ret, "R30: reset deassert failed\n");
		goto err_fs;
	}

	clk_disable_unprepare(ci->fs_clk);
	dev_info(&pdev->dev, "R30: USB clock and reset sequence completed\n");

"""
s = s[:start] + replacement + s[end:]
assert s.count("\nerr_mux:\n") == 1
assert "\nerr_fs:\n" not in s
s = s.replace("\nerr_mux:\n", "\nerr_fs:\n\tclk_disable_unprepare(ci->fs_clk);\nerr_mux:\n", 1)
p.write_text(s)
print("Verified and patched driver", blob)
