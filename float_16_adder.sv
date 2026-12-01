/* непосредственно сумматор, на вход принимает два числа, на выход даёт ответ */ 
module float_16_adder (
	input logic [15:0] a,
	input logic [15:0] b,
	
	output logic [15:0] sum,
	
	output logic V_exp,		// переполнение экспоненты (оно же по сути и есть настоящее переполнение)
	output logic V_mnt, 	// переполнение мантиссы [Если только V_exp, то считать это NaN, если V_exp и V_mnt, то это Infinity]
	output logic N 			// aught!
);
	
	
	
	/*--- сравниваем знаков (определяем, идёт ли речь по сути о сложении или о вычиатнии) ---*/
	logic do_subtract;
	assign do_subtract = a[15] ^ b[15]; // 1, если знаки разные
	
	/*--- сравниваем экспонентов (чтобы понять, какую из них сдвигать) --*/
	/////// ВАЖНОЕ ПРАВИЛО //////////
	// 10: (b) exp_2 > (a) exp_1,  //
	// 00: (b) exp_2 < (a) exp_1,  //
	// 01: (b) exp_2 = (a) exp_1   //
	/////////////////////////////////
	logic [1:0] sign_exp; 					// (какая экспонента больше)
	logic [4:0] shift_amount;
	exp_comparator cmp_exp (
		.exp_1(a[14:10]),
		.exp_2(b[14:10]),
		.step_wid(shift_amount),
		.sign(sign_exp)
	);
	
	/*--- надо ещё сравнит мантиссы на случай, когда при вычитании равные экспоненты 
	то есть когда знак у чисел отличается, а экспонента одинаковая, как нам понять, какой знако будет у ответа?
	конечно же знако числа с большей мантиссой! --*/
	logic [1:0] sign_mnt; 		// аналогично 10: 2>1, 00: 2<1, 01: 2=1
	mnt_comparator cmp_mnt (
		.mnt_1(a[9:0]),
		.mnt_2(b[9:0]),
		.sign(sign_mnt)
	);
	
	/*--- итого, какое число больше? --*/
	logic b_is_bigger;			// если 1, то b больше a (берём знак b), иначе a >= b (берём занк a).
	assign b_is_bigger = sign_exp[1] | (sign_exp[0] & sign_mnt[1]);
	
	
	
	
	/*--- сдвигаем мантиссы ---*/
	logic [10:0] mnt_small_unshifted;	// определяем число, кторое сейчас будем сдвигать
	assign mnt_small_unshifted = ({11{b_is_bigger}} & {1'b1, a[9:0]}) | ({11{~b_is_bigger}} & {1'b1, b[9:0]}); 	// отправляем на сдвиг мантиссу a если её экспонента меньше экспоненты b
	logic [10:0] mnt_small_shifted;		// сдвинутое число
	shifter shiffy (					// сдвигатель
		.argument(mnt_small_unshifted),
		.step_wid(shift_amount),	
		.response(mnt_small_shifted)
	);
	
	/*--- выбираем общую экспоненту ---*/
	logic [4:0] common_exp;	// общая экспонента
	assign common_exp = ({5{~b_is_bigger}} & a[14:10]) | ({5{b_is_bigger}} & b[14:10]); 
	
	/*--- складываем мантиссы ---*/
	logic res_sign;				// знако результата (по описанной логике: берём знак большего числа)
	logic [10:0] mnt_1;			// мантисса большего числа
	logic [10:0] mnt_2; 		// скорректированная (под вычитаение если оно есть) мантисса
	logic [10:0] sum_mnt;		// результат сложения
	
	assign res_sign = (~b_is_bigger & a[15]) | (b_is_bigger & b[15]); 
	assign mnt_1 = ({11{~b_is_bigger}} & {1'b1, a[9:0]}) | ({11{b_is_bigger}} & {1'b1, b[9:0]});  
	assign mnt_2 = ({11{do_subtract}} & ~mnt_small_shifted) | ({11{~do_subtract}} & mnt_small_shifted);
	
	mantissa_adder addreman_11 ( 	// сумматор мантисс 
		.mantissa_1(mnt_1),
		.mantissa_2(mnt_2),
		.c_in(do_subtract),
		.summanissa(sum_mnt),
		.V_m(V_mnt)					// мантиссы могут переполниться (юзер может считать это за число NaN)
	);
	
	/*--- нормализуем число (приводим мантиссу к виду 1.Μ, и соответсвенно меняем экспоненту) ---*/
	logic [4:0] norm_exp;
	logic [9:0] norm_mnt;
	normalizer normalizer_mnt (
		.basic_exponent(common_exp),
		.number(sum_mnt),
		.V_m(V_mnt),
		.normalized_number(norm_mnt),
		.target_exponent(norm_exp),
		.N(N),
		.V_e(V_exp)
	);
	
	assign sum = {res_sign, norm_exp, norm_mnt};
	
endmodule

/* /// МОДУЛИ /// */

/* пятибитный сложитель (вычитатель), используемый для экспонент */
module exp_subtractor (
	input logic [4:0] a,
	input logic [4:0] b,
	input logic sub_op, // просто флаг вычитания
	
	output [4:0] diff,
	output c_out
);

	logic [4:0] b_inv;
	logic c_in;
	logic [3:0] sum_low;
	logic c_mid;
	logic sum_high;

    b_subtractor_prep #(.bits(5)) prep (
        .b(b),
        .sub_op(sub_op),
        .b_out(b_inv),
        .c_in(c_in)
    );
	
	lookahead_4_adder adder_low (
        .a(a[3:0]),
        .b(b_inv[3:0]),
        .c_in(c_in),
        .a_out(sum_low),
		.g_P(),
		.g_G(),
        .c_out(c_mid)
    );
	
	assign sum_high = a[4] ^ b_inv[4] ^ c_mid;
    assign c_out    = (a[4] & b_inv[4]) | (c_mid & (a[4] ^ b_inv[4]));

    assign diff   = {sum_high, sum_low};

endmodule

/* сравнитель экспонентов, ны выход даёт какая больше и величину сдвига вправо для мантиссы */
module exp_comparator (
	input logic [4:0] exp_1,	// первый вход
	input logic [4:0] exp_2,	// второй вход
	
	output logic [1:0] sign,	// 10 exp_2 > exp_1 , 00 <, 01 =
	output logic [4:0] step_wid	// шаг сдвига
);
	logic [4:0] diff;
	logic c_out;
	exp_subtractor sub_exp ( 				// сравнение через вычитание
		.a(exp_1),
		.b(exp_2),
		.sub_op(1'b1),
		.diff(diff),
		.c_out(c_out)
	);
	
	logic [4:0] diff_is_neg;
	exp_subtractor important_negotiations ( // инверсия через вычитание из нуля
		.a(5'b00000),
		.b(diff),
		.sub_op(1'b1),
		.diff(diff_is_neg),
		.c_out()
	);
	
	assign sign[0] = (diff == 5'b00000);
	assign sign[1] = ~c_out; 				// занимали => больше
	
	assign step_wid = ({5{c_out}} & diff) | ({5{~c_out}} & diff_is_neg);
endmodule

/* сравнитель мантисс */
module mnt_comparator (
	input logic [9:0] mnt_1,
	input logic [9:0] mnt_2,
	
	output logic [1:0] sign // 10: m2>m1, 01: m2<m1, 00 m2<m1
);
	assign sign[0] = (mnt_1 == mnt_2);
	assign sign[1] = (mnt_2 > mnt_1);
endmodule

/* сдвиг мантисов по разности экспонентов */
module shifter ( 
	input logic [10:0] argument, 	// сам аргумент
	input logic [4:0] step_wid,		// ширина шага сдвига
	
	output logic [10:0] response	// сдвинутый аргумент
);
	always_comb begin
		case (step_wid)
			5'd0:
				response = argument;
			5'd1: 
				response = {1'd0, argument[10:1]};
			5'd2:
				response = {2'd0, argument[10:2]};
			5'd3:
				response = {3'd0, argument[10:3]};
			5'd4:
				response = {4'd0, argument[10:4]};
			5'd5:
				response = {5'd0, argument[10:5]};
			5'd6:
				response = {6'd0, argument[10:6]};
			5'd7:
				response = {7'd0, argument[10:7]};
			5'd8:
				response = {8'd0, argument[10:8]};
			5'd9:
				response = {9'd0, argument[10:9]};
			5'd10:
				response = {10'd0, argument[10]}; 	// если сдвиг на 10, то оставляем только самый первый бит
			default:
				response = {11'd0};  				// если сдвига нет, то не сдвигает
		endcase
	end
endmodule

module mantissa_adder (
	input [10:0] mantissa_1,
	input [10:0] mantissa_2,
	input c_in,
	
	output [10:0] summanissa,
	output V_m
);

	// 74182 для подсчёта переходных битов
	logic [3:0] global_propagation;
	logic [3:0] global_generation;
	logic [3:0] c_transient_bits;
	lookahead_adders_conductor adders_conductor_1 (
		.g_P(global_propagation),
		.g_G(global_generation),
		.c_in(c_in),

		.c_out(c_transient_bits),
		// и для того, чтобы его самого можно было объединять в глобально-глобальную схему:
		.gg_P(), // здесь заполнять это нечем
		.gg_G()
	);
	assign global_propagation[3] = 1'b0;
	assign global_generation[3] = 1'b0;
	
	logic c_low;
	logic [3:0] sum_low;
	lookahead_4_adder lower_4_bits (
		.a(mantissa_1[3:0]),
        .b(mantissa_2[3:0]),
        .c_in(c_in),
        .a_out(sum_low),
        .g_P(global_propagation[0]),
		.g_G(global_generation[0]),
		.c_out()
	);
	logic c_mid;
	logic [3:0] sum_med;
	lookahead_4_adder median_4_bits (
		.a(mantissa_1[7:4]),
        .b(mantissa_2[7:4]),
        .c_in(c_transient_bits[0]),
        .a_out(sum_med),
		.g_P(global_propagation[1]),
		.g_G(global_generation[1]),
        .c_out()
	);
	logic [3:0] sum_high;
	lookahead_4_adder higher_4_bits (
		.a({1'b0, mantissa_1[10:8]}),
        .b({1'b0, mantissa_2[10:8]}),
        .c_in(c_transient_bits[1]),
        .a_out(sum_high),
        .g_P(global_propagation[2]),
		.g_G(global_generation[2]),
		.c_out()
	);
	assign V_m = sum_high[3];
	assign summanissa = {sum_high[2:0], sum_med, sum_low};

endmodule

module normalizer (
	input logic [4:0] basic_exponent,
	input logic [10:0] number,
	input logic V_m,
	
	output logic [9:0] normalized_number,
	output logic [4:0] target_exponent,
	output logic N,
	output logic V_e
);
	logic [11:0] full_number;
	assign full_number = {V_m, number};
	
	logic [7:0] seeker_8;
	logic [3:0] seeker_4;
	logic [1:0] seeker_2;
	logic [3:0] exact_position;
	logic [2:0] positioner;
	logic [3:0] shift_left_amt;
	logic [11:0] shifted_full;
	
	/*--- 1. сдвиг экспоеннты на случай если мантисса выходит за границы своего регистра, мы можем увеличить экспоненту
	вот только экспонента в этот момент может тоже переполниться, надо помнить об этом	---*/
	logic [4:0] adjusted_exponent;
	logic c_add_exp;
	exp_subtractor exp_add_inst (
		.a(basic_exponent),
		.b(5'b00001),
		.sub_op(1'b0),
		.diff(adjusted_exponent),
		.c_out(c_add_exp) // флаг переполнения экспоненты
	);
	
	assign V_e = c_add_exp;
	
	/*--- 2. сдвиг экспоненты на случай если мантисса отстаёт по типу 0.001Μ, в таком случае нетт риска переполнить экспоненту,
	но надо аккуратно сдвинуть её выправо на значение сдвига (может конфликтовать с always_comb) ---*/
	// количество сдвига shift_left_amt = 10 - exact_position//
	logic [3:0] prep_exact_position;
	b_subtractor_prep #(.bits(4)) ex_pos_subtractor(
		.b(exact_position),
		.sub_op(1'b1),
		.b_out(prep_exact_position),
		.c_in()
	);
	lookahead_4_adder calc_shift_left_amt (
		.a(4'd10),
        .b(prep_exact_position),
        .c_in(1'b1),
        .a_out(shift_left_amt),
        .g_P(),
		.g_G(),
		.c_out()
	);
	// действие вычитания экспоненты basic_exponent - shift_left_amt //
	logic [4:0] shift_left_amt_ext;
	assign shift_left_amt_ext = {1'b0, shift_left_amt}; 
	
	logic [4:0] shifted_exponent;
	exp_subtractor exp_subtract_inst (
		.a(basic_exponent),
		.b(shift_left_amt_ext),
		.sub_op(1'b1), 
		.diff(shifted_exponent),
		.c_out()
	);
	
	
	/*--- тут я исполльзую некое подобие бинарного поиска, чтобы найти, где именно начинается мантисса, и насколько её сдвигать */
	always_comb begin
		
		// технически это мультиплексоры (но я так и быть, позволю здесь синтезатору самому их создать)
		normalized_number = 10'd0;
		target_exponent = basic_exponent;
		N = 1'b0;
		//shift_left_amt = 4'd0;
		shifted_full = 12'd0;
		exact_position = 4'd0;
		positioner = 3'd0;
		seeker_8 = 8'd0;
		seeker_4 = 4'd0;
		seeker_2 = 2'd0;
		
		if (full_number == 12'd0) begin
			N = 1'b1;
			target_exponent = 5'd0;
		end else if (V_m) begin // увеличиваем экспоненту
			normalized_number = full_number[10:1]; 
			target_exponent = adjusted_exponent; // basic_exponent + 1; // да, это порождает синтезированный сумматор, но в always_comb нельзя засунуть свой модуль		
		end else begin // уменьшаем экспоненту
			// отсюда начинается САМОЕ ИНТЕРЕСНОЕ
			if (number[10] == 1'b1) begin
				exact_position = 4'd10;
			end else if (number[9] == 1'b1) begin
				exact_position = 4'd9;
			end else if (number[8] == 1'b1) begin
				exact_position = 4'd8;
			end else begin
				seeker_8 = number[7:0];
				if (seeker_8[7:4] == 4'b0) begin
					seeker_4 = seeker_8[3:0];
					positioner[2] = 1'b0; // адрес явно меньше 4
				end else begin
					seeker_4 = seeker_8[7:4];
					positioner[2] = 1'b1; // адрес явно больше 4
				end
					
				if (seeker_4[3:2] == 2'b00) begin
					seeker_2 = seeker_4[1:0];
					positioner[1] = 1'b0; // + подадрес явно меньше 2
				end else begin
					seeker_2 = seeker_4[3:2];
					positioner[1] = 1'b1; // + подадрес явно больше 2
				end
					
				if (seeker_2[1] == 1'b1) begin
					positioner[0] = 1'b1; // ++ подподадрес 1
				end else if (seeker_2[0] == 1'b1) begin
					positioner[0] = 1'b0; // ++ подподадрес 0
				end
				exact_position = {1'b0, positioner};
			end
			// а здесь ОНО заканчивается (тем, что мы наши, где же всё таки эта единица)
			
			//shift_left_amt = shifted_exponent; //4'd10 - exact_position;
			//shifted_full = {1'b0, number} << shift_left_amt;	
			case (shift_left_amt)
				4'd0:
					shifted_full = number;
				4'd1: 
					shifted_full = {number[9:0], 1'd0};
				4'd2:
					shifted_full = {number[8:0], 2'd0};
				4'd3:
					shifted_full = {number[7:0], 3'd0};
				4'd4:
					shifted_full = {number[6:0], 4'd0};
				4'd5:
					shifted_full = {number[5:0], 5'd0};
				4'd6:
					shifted_full = {number[4:0], 6'd0};
				4'd7:
					shifted_full = {number[3:0], 7'd0};
				4'd8:
					shifted_full = {number[2:0], 8'd0};
				4'd9:
					shifted_full = {number[1:0], 9'd0};
				4'd10:
					shifted_full = {number[0], 10'd0}; 	// если сдвиг на 10, то оставляем только самый первый бит
				default:
					shifted_full = {11'd0};  				// cдвиг странный, то не сдвигает
			endcase
			normalized_number = shifted_full[10:1];
			target_exponent = shifted_exponent;//basic_exponent - shift_left_amt;
			
		end
	end
endmodule