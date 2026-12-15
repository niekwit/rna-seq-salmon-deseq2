Provide experimental information in `config.yml``:

```
genome: human # human or mouse
gencode_genome_build: "44"
fdr_cutoff: 0.05 # adj p value cut off for volcano plots
fc_cutoff: 0.5 # log2 fold change cut off for volcano plots
salmon-quant: 
  extra_params: "" # additional arguments to pass to Salmon
salmon-index:
  extra_params: "--gencode"
deseq2:
  design: "" # custom model for DESeq2
  levels: ["gene", "transcript"] # gene and/or transcript level
interactive_report: # results/interactive_report.html
  string_db:
    # query STRING-db (needs internet) for enrichment and networks of the
    # up- and down-regulated genes of each comparison (gene level only)
    run: True
    top_genes: 100 # number of most significant genes in the network image
resources: # computing resources
  trim:
    cpu: 8
    time: 60
  fastqc:
    cpu: 4
    time: 60
  mapping:
    cpu: 8
    time: 120
  deseq2:
    cpu: 6
    time: 60 
  plotting:
    cpu: 2
    time: 20
```

`interactive_report.string_db.run` queries STRING-db over the internet for enrichment and networks of the significant genes in `results/interactive_report.html`. Set it to `False` when the workflow runs without internet access.
