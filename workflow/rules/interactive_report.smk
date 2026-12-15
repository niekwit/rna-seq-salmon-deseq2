if run_string_db():

    rule string_db:
        input:
            csv="results/deseq2/gene/{comparison}.csv",
        output:
            enrichment="results/interactive_report/stringdb/gene/{comparison}/{direction}/enrichment.csv",
            svg="results/interactive_report/stringdb/gene/{comparison}/{direction}/network.svg",
            id_mapping="results/interactive_report/stringdb/gene/{comparison}/{direction}/id_mapping.csv",
            version="results/interactive_report/stringdb/gene/{comparison}/{direction}/string_version.txt",
            meta="results/interactive_report/stringdb/gene/{comparison}/{direction}/meta.json",
        params:
            species=string_db_species(),
            fdr=config["fdr_cutoff"],
            lfc=config["fc_cutoff"],
            top_genes=interactive_report_config()["string_db"]["top_genes"],
            outdir=lambda wildcards, output: os.path.dirname(output.meta),
        wildcard_constraints:
            comparison="|".join(COMPARISONS),
            direction="up|down",
        # STRING-db is queried over the internet, which cluster compute nodes
        # often lack: run on the submitting node.
        localrule: True
        threads: 1
        resources:
            runtime=config["resources"]["plotting"]["time"],
        conda:
            "../envs/rnaseq-report.yml"
        log:
            "logs/interactive_report/string_db_{comparison}_{direction}.log",
        shell:
            "rnaseq-report string-db "
            "--results {input.csv} "
            "--direction {wildcards.direction} "
            "--species {params.species} "
            "--fdr {params.fdr} "
            "--lfc {params.lfc} "
            "--top-genes {params.top_genes} "
            "--set gene "
            "--outdir {params.outdir} "
            "> {log} 2>&1"


rule interactive_report:
    input:
        samples="config/samples.csv",
        mapping_rates="results/plots/mapping_rates.csv",
        csv=expand(
            "results/deseq2/{level}/{comparison}.csv",
            level=LEVELS,
            comparison=COMPARISONS,
        ),
        vst=expand("results/deseq2/{level}/vst.csv.gz", level=LEVELS),
        string=string_db_targets(),
    output:
        html=report(
            "results/interactive_report.html",
            caption="../report/interactive_report.rst",
            category="Interactive report",
        ),
    params:
        args=interactive_report_args(),
        fdr=config["fdr_cutoff"],
        lfc=config["fc_cutoff"],
        species=string_db_species(),
        title=f"rna-seq-salmon-deseq2 {VERSION}",
    threads: 1
    resources:
        runtime=config["resources"]["plotting"]["time"],
    conda:
        "../envs/rnaseq-report.yml"
    log:
        "logs/interactive_report/build.log",
    shell:
        "rnaseq-report build "
        "--samples {input.samples} "
        "--mapping-rates {input.mapping_rates} "
        "--species {params.species} "
        "--fdr {params.fdr} "
        "--lfc {params.lfc} "
        "{params.args} "
        "--title '{params.title}' "
        "--output {output.html} "
        "> {log} 2>&1"
